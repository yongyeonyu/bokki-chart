import CoreGraphics
import ImageIO
import PhotosUI
import SwiftUI

/// A temporary SDR preview of the exact creative transform used for LUT export.
/// The selected photo and rendered previews live only in this view's memory.
struct PhotoComparisonView: View {
    let chart: PatchChart
    var initialImage: CGImage? = nil

    @State private var selection: PhotosPickerItem?
    @State private var chosenImage: CGImage?
    @State private var rendered: Preview?
    @State private var failedKey: RenderKey?
    @State private var loadingPhoto = false
    @State private var photoFailed = false
    @State private var reveal = 0.5

    private struct RenderKey: Hashable {
        let image: ObjectIdentifier
        let colors: [Vec3]
        let version: Int?
        let amount: Double?
        let cubeProfile: String?
        let cubeStorage: UInt?

        init(image: CGImage, chart: PatchChart) {
            self.image = ObjectIdentifier(image)
            let patches = chart.photoLookFormat == .one ? Array(chart.patches.prefix(32)) : chart.patches
            colors = chart.photoSamples ?? patches.map { $0.spec.encoded(in: .rec709) }
            version = chart.photoLookVersion
            amount = chart.photoLookAmount
            cubeProfile = chart.storedCube?.profile.rawValue
            // Imported/pair cubes are immutable arrays shared while editing. The
            // backing identity distinguishes cubes without hashing every entry.
            cubeStorage = chart.storedCube?.cube.values.withUnsafeBufferPointer { buffer in
                buffer.baseAddress.map { UInt(bitPattern: $0) }
            }
        }
    }

    private struct Preview {
        let key: RenderKey
        let images: ComparisonImages
    }

    private static let sample: CGImage? = {
        guard let url = Bundle.main.url(forResource: "ChartSunset", withExtension: "png"),
              let data = try? Data(contentsOf: url) else { return nil }
        return ComparisonImages.thumbnail(data)
    }()
    private var sourceImage: CGImage? { chosenImage ?? initialImage ?? Self.sample }
    private var renderKey: RenderKey? { sourceImage.map { RenderKey(image: $0, chart: chart) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let rendered, rendered.key == renderKey {
                comparison(rendered.images)
            } else if sourceImage != nil, failedKey != renderKey {
                ProgressView(tr("사진 비교 중"))
                    .frame(maxWidth: .infinity, minHeight: 320)
            }

            PhotosPicker(selection: $selection, matching: .images, preferredItemEncoding: .current) {
                Label(sourceImage == nil ? tr("비교할 사진 선택") : tr("다른 사진 선택"),
                      systemImage: "photo.on.rectangle")
            }
            if chosenImage == nil && initialImage == nil {
                Text(tr("예시 사진 · 노을")).font(.caption).foregroundStyle(.secondary)
            }
            if loadingPhoto {
                ProgressView(tr("사진 비교 중"))
            }
            if photoFailed || (failedKey != nil && failedKey == renderKey) {
                Text(tr("사진 미리보기를 만들 수 없습니다."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .task(id: selection) {
            guard let selection else { return }
            loadingPhoto = true
            photoFailed = false
            defer { if !Task.isCancelled { loadingPhoto = false } }
            guard let data = try? await selection.loadTransferable(type: Data.self), !Task.isCancelled else {
                if !Task.isCancelled { photoFailed = true }
                return
            }
            let worker = Task.detached(priority: .userInitiated) { ComparisonImages.thumbnail(data) }
            let image = await withTaskCancellationHandler(operation: { await worker.value }, onCancel: { worker.cancel() })
            guard !Task.isCancelled else { return }
            if let image { chosenImage = image; reveal = 0.5 }
            else { photoFailed = true }
        }
        .task(id: renderKey) {
            failedKey = nil
            guard let image = sourceImage, let key = renderKey else { return }
            guard let look = PhotoLookLUT(chart: chart) else {
                failedKey = key
                return
            }
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled else { return }
            let worker = Task.detached(priority: .userInitiated) { ComparisonImages.render(image, with: look) }
            let images = await withTaskCancellationHandler(operation: { await worker.value }, onCancel: { worker.cancel() })
            guard !Task.isCancelled else { return }
            if let images { rendered = Preview(key: key, images: images) }
            else { failedKey = key }
        }
    }

    private func comparison(_ images: ComparisonImages) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(tr("원본"))
                Spacer()
                Text(tr("룩 적용"))
            }
            .font(.caption.weight(.semibold))
            GeometryReader { proxy in
                let ratio = CGFloat(images.before.width) / CGFloat(images.before.height)
                let width = min(proxy.size.width, proxy.size.height * ratio)
                let height = width / ratio
                ZStack(alignment: .leading) {
                    Image(decorative: images.after, scale: 1).resizable()
                    Image(decorative: images.before, scale: 1).resizable()
                        .mask(alignment: .leading) {
                            Rectangle().frame(width: width * reveal)
                        }
                    Rectangle()
                        .fill(.white)
                        .frame(width: 2)
                        .shadow(color: .black.opacity(0.65), radius: 1)
                        .position(x: width * reveal, y: height / 2)
                    Image(systemName: "arrow.left.and.right")
                        .font(.caption.bold())
                        .foregroundStyle(.black)
                        .frame(width: 32, height: 32)
                        .background(.white, in: Circle())
                        .shadow(color: .black.opacity(0.35), radius: 3)
                        .position(x: min(max(16, width * reveal), max(16, width - 16)), y: height / 2)
                }
                .frame(width: width, height: height)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                    guard width > 0 else { return }
                    reveal = min(max(Double(value.location.x / width), 0), 1)
                })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityHidden(true)
            }
            .frame(height: 252)
            Text(tr("전후 사진을 드래그해 비교하세요."))
                .font(.caption)
                .foregroundStyle(.secondary)
            Slider(value: $reveal, in: 0...1)
                .accessibilityLabel(tr("비교 위치"))
        }
        .accessibilityIdentifier("photo-comparison")
    }
}

private struct ComparisonImages {
    let before: CGImage
    let after: CGImage
    private static let maxDimension = 1_024

    static func thumbnail(_ data: Data) -> CGImage? {
        guard !Task.isCancelled,
              let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        // Apply the source's orientation and decode at preview resolution.
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxDimension
        ] as CFDictionary)
    }

    static func render(_ source: CGImage, with look: PhotoLookLUT) -> Self? {
        guard !Task.isCancelled, source.width > 0, source.height > 0,
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let scale = min(1.0, Double(maxDimension) / Double(max(source.width, source.height)))
        let width = max(1, Int((Double(source.width) * scale).rounded()))
        let height = max(1, Int((Double(source.height) * scale).rounded()))
        let rowBytes = width * 4
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
        var rgba = [UInt8](repeating: 0, count: rowBytes * height)
        let drawn = rgba.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: rowBytes, space: space,
                                          bitmapInfo: info.rawValue) else { return false }
            // The same white background used by the palette extractor keeps
            // transparent source images consistent in both previews.
            context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
            let bounds = CGRect(x: 0, y: 0, width: width, height: height)
            context.fill(bounds)
            context.interpolationQuality = .high
            context.draw(source, in: bounds)
            return true
        }
        func makeImage(_ pixels: [UInt8]) -> CGImage? {
            guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
            return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                           bytesPerRow: rowBytes, space: space, bitmapInfo: info, provider: provider,
                           decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        }
        guard drawn, !Task.isCancelled, let before = makeImage(rgba) else { return nil }

        let rec709 = (0...255).map { ColorMath.encodeRec709(ColorMath.decodeSRGB(Double($0) / 255)) }
        func sRGBByte(_ value: Double) -> UInt8 {
            let encoded = ColorMath.encodeSRGB(ColorMath.decodeRec709(value))
            return UInt8((encoded * 255).rounded())
        }
        for y in 0..<height {
            guard !Task.isCancelled else { return nil }
            for offset in stride(from: y * rowBytes, to: (y + 1) * rowBytes, by: 4) {
                let input = Vec3(rec709[Int(rgba[offset])], rec709[Int(rgba[offset + 1])], rec709[Int(rgba[offset + 2])])
                let output = look.look(input)
                rgba[offset] = sRGBByte(output.x)
                rgba[offset + 1] = sRGBByte(output.y)
                rgba[offset + 2] = sRGBByte(output.z)
            }
        }
        guard !Task.isCancelled, let after = makeImage(rgba) else { return nil }
        return Self(before: before, after: after)
    }
}
