import CoreImage.CIFilterBuiltins
import ImageIO
import PhotosUI
import SwiftUI

/// The source and the sampled grids use encoded Display P3. Keep the cube
/// operation unmanaged so CI does not linearize the grid coordinates again.
actor PhotoLookRenderer {
    static let shared = PhotoLookRenderer()
    private static let space = CGColorSpace(name: CGColorSpace.displayP3)!
    private let pipeline = ChartPhotoPipeline()
    private lazy var samples = Self.load("LookPreview")
    private lazy var sensorSamples = Self.load("LookSensorPreview")

    private static func load(_ name: String) -> [String: Data] {
        guard let url = Bundle.main.url(forResource: name, withExtension: "plist"),
              let bytes = try? Data(contentsOf: url, options: .mappedIfSafe),
              let tables = try? PropertyListDecoder().decode([String: Data].self, from: bytes)
        else { return [:] }
        return tables
    }

    func thumbnail(_ data: Data) -> CGImage? { sample(data)?.image }

    fileprivate func sample(_ data: Data) -> SamplePhoto? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 960,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let buffer = CGContext(data: nil, width: thumb.width, height: thumb.height,
                                     bitsPerComponent: 8, bytesPerRow: 0, space: Self.space,
                                     bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        buffer.draw(thumb, in: CGRect(x: 0, y: 0, width: thumb.width, height: thumb.height))
        guard let image = buffer.makeImage() else { return nil }
        // Check before flattening to our SDR thumbnail loses the original range information.
        var hdr = thumb.colorSpace?.isHDR() == true ||
            CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, 0, kCGImageAuxiliaryDataTypeHDRGainMap) != nil
        if #available(iOS 18, *) {
            hdr = hdr || thumb.contentHeadroom > 1 ||
                CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, 0, kCGImageAuxiliaryDataTypeISOGainMap) != nil
        }
        return SamplePhoto(image: image, hdr: hdr)
    }

    func render(_ photo: CGImage, id: String, level: Int, adaptive: Bool = false) -> CGImage? {
        if level == 0 { return photo }
        guard let table = id.contains("@") ? sensorSamples[id] : samples[id] else { return nil }
        return pipeline.render(photo, table: table, level: level, city: id, adaptive: adaptive)
    }
}

private struct SamplePhoto: Identifiable {
    let id = UUID()
    let image: CGImage
    let hdr: Bool
    var demo = false

    // Same central patches, two scene means. Never use this frame as the filming slate.
    static func chart(city: String, bright: Bool) -> SamplePhoto? {
        guard let colors = CityLook.resolve(city)?.levels.first,
              let image = ChartPhotoPipeline.chart(colors, bright: bright) else { return nil }
        return SamplePhoto(image: image, hdr: false, demo: true)
    }
}

private struct PhotoGrade: Equatable {
    let photo: UUID?
    let city: String
    let level: Int
    let adaptive: Bool
}

/// A picker selection is valid for this screen only. Saved recipes never contain a photo.
struct LookPhotoPreview<Patches: View>: View {
    let city: String
    let level: Int
    let log: Bool
    @Binding var adaptive: Bool
    @State private var bright = false
    @ViewBuilder let patches: () -> Patches
    @State private var selection: PhotosPickerItem?
    @State private var source: SamplePhoto?
    @State private var result: (PhotoGrade, CGImage)?
    @State private var fraction = 0.5
    @State private var failed = false
    @State private var loading = false

    private var name: String? { ChartAdaptiveLook.names[city] }
    private var effect: String {
        switch city {
        case "shotguide-otaru_snow": tr("밝은 눈과 흰색의 미세한 명암을 살립니다.")
        case "shotguide-jeonju_table": tr("따뜻한 음식 색과 질감을 살리고 흰 접시의 색은 유지합니다.")
        case "shotguide-golden_years_film": tr("밝기에 따라 필름 색과 입자를 더하고 밝은 곳에 붉은 빛이 번집니다.")
        case "shotguide-tokyo_street": tr("어두운 표면에 주변 네온의 반사광을 더합니다.")
        default: tr("사진 전체 밝기에 맞춰 그늘과 밝은 부분을 조절합니다.")
        }
    }

    private var eligible: Bool {
        name != nil && !log && source?.hdr == false
    }

    private var request: PhotoGrade {
        PhotoGrade(photo: source?.id, city: city, level: level, adaptive: eligible && adaptive && level > 0)
    }

    var body: some View {
        VStack(spacing: 10) {
            if name != nil && !log && (source == nil || source?.demo == true) {
                Picker(tr("주변 밝기"), selection: Binding(
                    get: { source == nil ? 0 : (bright ? 2 : 1) },
                    set: { index in
                        guard index != 0 else { clear(); return }
                        bright = index == 2
                        if source == nil { adaptive = true; fraction = 0.5 }
                        source = SamplePhoto.chart(city: city, bright: bright)
                    })) {
                    Text(tr("기본 룩")).tag(0)
                    Text(tr("어두운 배경")).tag(1)
                    Text(tr("밝은 배경")).tag(2)
                }.pickerStyle(.segmented).disabled(loading)
            }
            if let photo = source {
                if eligible {
                    Toggle(isOn: $adaptive) { Text(verbatim: (name ?? "") + " " + tr("적응형 미리보기")) }
                        .accessibilityIdentifier("look.\(name?.lowercased() ?? "city").adaptive")
                        .disabled(level == 0)
                    Text(verbatim: effect + " " + (request.adaptive ? tr("적응형 QR은 지원 버전의 Filter에서 SDR 영상에 자동 적용됩니다. 구버전에서는 적응형을 끄고 다시 촬영하세요.") : tr("QR에는 기본 룩만 전달됩니다.")))
                        .font(.caption).frame(maxWidth: .infinity, alignment: .leading)
                } else if ChartAdaptiveLook.names[String(city.prefix { $0 != "@" })] != nil {
                    Text(tr("적응형 비교는 Normal과 기본 룩을 고르고 SDR 사진을 열면 사용할 수 있습니다."))
                        .font(.caption).frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack {
                    Text("ORIGINAL")
                    Spacer()
                    Text(request.adaptive ? "ADAPTIVE" : "LOOK")
                }.font(.caption2.monospaced()).tracking(1)
                if let result, result.0 == request {
                    split(photo.image, result.1)
                } else {
                    Image(decorative: photo.image, scale: 1).resizable().scaledToFit()
                        .frame(maxHeight: 230).opacity(0.4).overlay { ProgressView().tint(.white) }
                }
                Text(request.adaptive ? tr("경계선을 밀어 비교하세요. 얼굴 보호와 로그 변환은 제외됩니다.") : tr("경계선을 밀어 비교하세요. 일반 사진의 색감 예시로, 로그 변환과 피부·질감 효과는 제외됩니다."))
                    .font(.caption).foregroundStyle(.white.opacity(0.8)).frame(maxWidth: .infinity, alignment: .leading)
            } else {
                patches()
                if name != nil && !log {
                    Text(tr("배경을 고르거나 SDR 사진으로 적응형 룩을 비교하세요."))
                        .font(.caption).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            HStack {
                PhotosPicker(selection: $selection, matching: .images, preferredItemEncoding: .current) {
                    Label(source == nil ? tr("내 사진으로 비교") : tr("사진 바꾸기"), systemImage: "photo.on.rectangle")
                        .frame(minHeight: 44)
                }.disabled(loading)
                Spacer()
                if loading {
                    ProgressView().tint(.white)
                    Button(tr("취소")) {
                        selection = nil
                        loading = false
                    }.frame(minWidth: 44, minHeight: 44)
                } else if source != nil {
                    Button { clear() } label: {
                        Label(tr("색상표"), systemImage: "square.grid.3x2").frame(minHeight: 44)
                    }
                }
            }.font(.subheadline.weight(.medium)).buttonStyle(.plain)
        }
        .onChange(of: city) { _, _ in if source?.demo == true && name == nil { clear() } }
        .onChange(of: log) { _, _ in if source?.demo == true { clear() } }
        .onChange(of: eligible) { _, allowed in if !allowed { adaptive = false } }
        .task(id: selection) {
            guard let item = selection else { return }
            loading = true
            // Re-selecting the same photo can produce an equal picker item.
            // A cancelled load must not clear the replacement task's selection.
            defer {
                if !Task.isCancelled, selection == item {
                    loading = false
                    selection = nil
                }
            }
            let data = try? await item.loadTransferable(type: Data.self)
            guard !Task.isCancelled, selection == item else { return }
            if let data, let photo = await PhotoLookRenderer.shared.sample(data) {
                guard !Task.isCancelled, selection == item else { return }
                fraction = 0.5
                if photo.hdr { adaptive = false }
                source = photo
            } else if !Task.isCancelled && selection == item { failed = true }
        }
        .task(id: request) {
            let key = request
            guard let photo = source else { result = nil; return }
            let image = await PhotoLookRenderer.shared.render(photo.image, id: key.city, level: key.level, adaptive: key.adaptive)
            guard !Task.isCancelled, request == key else { return }
            if let image { result = (key, image) }
            else { clear(); failed = true }
        }
        .alert(tr("사진 미리보기를 만들 수 없습니다"), isPresented: $failed) {
            Button(tr("닫기")) {}
        } message: {
            Text(tr("사진을 다시 선택하거나 색상표로 비교하세요. 촬영 설정은 그대로 유지됩니다."))
        }
    }

    private func clear() {
        adaptive = false
        selection = nil
        loading = false
        source = nil
        result = nil
    }

    private func split(_ original: CGImage, _ graded: CGImage) -> some View {
        Image(decorative: graded, scale: 1).resizable().scaledToFit()
            .overlay {
                GeometryReader { geo in
                    let x = geo.size.width * fraction
                    Image(decorative: original, scale: 1).resizable()
                        .mask(alignment: .leading) { Rectangle().frame(width: x) }
                    Rectangle().fill(.white).frame(width: 2).position(x: x, y: geo.size.height / 2)
                    Image(systemName: "arrow.left.and.right").font(.caption.bold()).foregroundStyle(.black)
                        .frame(width: 32, height: 32).background(.white, in: Circle())
                        .position(x: min(max(16, x), geo.size.width - 16), y: geo.size.height / 2)
                        .allowsHitTesting(false)
                    Color.clear.contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                            fraction = min(1, max(0, drag.location.x / max(1, geo.size.width)))
                        })
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .frame(maxHeight: 230)
            .accessibilityElement()
            .accessibilityLabel(tr("원본 비율"))
            .accessibilityValue(Text(fraction, format: .percent))
            .accessibilityAdjustableAction { direction in
                fraction = min(1, max(0, fraction + (direction == .increment ? 0.1 : -0.1)))
            }
    }
}
