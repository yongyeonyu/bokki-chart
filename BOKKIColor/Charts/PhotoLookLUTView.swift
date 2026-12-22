import SwiftUI
import UniformTypeIdentifiers

private struct LUTDocument: FileDocument {
    static var readableContentTypes: [UTType] { [UTType(filenameExtension: "cube") ?? .data] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self.data = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct PhotoLookLUTView: View {
    let chart: PatchChart
    @State private var purchase = ChartPurchase.shared
    @State private var input: PhotoLookInput = .rec709
    @State private var source: PhotoLookConversion?
    @State private var confirmed = false
    @State private var importing = false
    @State private var exporting = false
    @State private var document: LUTDocument?
    @State private var error: String?
    @State private var processing = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                if let candidate = PhotoLookLUT(chart: chart) {
                    Section(tr("창작 룩 미리보기")) {
                        Text(chart.title)
                        preview(candidate)
                        Text(chart.storedCube.map { $0.paired ? CubeMode.pair.title : tr("가져온 LUT") } ?? tr("사진 팔레트에서 추정한 전역 색 변환입니다."))
                            .font(.footnote)
                    }
                    if purchase.unlocked {
                        Section(tr("전후 비교")) { PhotoComparisonView(chart: chart) }
                    }
                    Section(tr("입력 프로필")) {
                        Picker(tr("입력 프로필"), selection: $input) {
                            ForEach(PhotoLookInput.allCases) { Text($0.title).tag($0) }
                        }
                        if let camera = input.camera {
                            Link(camera.name + " · DJI D-Log M → Rec.709", destination: camera.download)
                            Button(tr("원본 변환 .cube 선택")) { importing = true }
                            if let source { Text(source.name).font(.caption) }
                            Toggle(tr("기종별 DJI 원본이며 아직 로그 변환하지 않은 영상입니다."), isOn: $confirmed)
                                .disabled(source == nil)
                        } else {
                            Toggle(input == .sRGB ? tr("입력 사진은 sRGB입니다.") : tr("입력 영상은 이미 Rec.709로 준비되어 있습니다."), isOn: $confirmed)
                        }
                    }
                    Section(input == .sRGB ? "sRGB · 0–1 · .cube" : "Rec.709 · BT.709 · 0–1 · .cube") {
                        Text(input == .sRGB ? "sRGB → PHOTO LOOK" : input.camera == nil ? "Rec.709 → PHOTO LOOK" : "D-Log M → Rec.709 → PHOTO LOOK")
                        Text(tr("편집기에서 로그 변환 및 룩이 중복 적용되지 않도록 확인하세요."))
                            .font(.footnote)
                        if purchase.unlocked {
                            Button(tr("LUT 검증 및 내보내기")) {
                                processing = true
                                let snapshot = input, conversion = source, approved = confirmed
                                Task {
                                    defer { processing = false }
                                    do {
                                        let data = try await Task.detached(priority: .userInitiated) {
                                            try candidate.export(input: snapshot, source: conversion, confirmed: approved, unlocked: true)
                                        }.value
                                        guard purchase.unlocked, input == snapshot, confirmed == approved,
                                              source?.sha256 == conversion?.sha256 else { return }
                                        document = LUTDocument(data: data)
                                        exporting = true
                                    } catch { self.error = error.localizedDescription }
                                }
                            }.disabled(!confirmed || (input.camera != nil && source == nil) || processing)
                            if processing { ProgressView() }
                        } else { ChartPurchaseControls() }
                    }
                }
            }
            .navigationTitle("PHOTO LOOK · LUT")
            .toolbar { Button(tr("닫기")) { dismiss() } }
            .onAppear {
                if chart.storedCube?.profile == .sRGB { input = .sRGB }
            }
            .onChange(of: input) { source = nil; confirmed = false }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { result in
                do {
                    guard let camera = input.camera else { return }
                    let url = try result.get()
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    source = nil; confirmed = false
                    let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                    guard size > 0, size < 32_000_000 else { throw PhotoLookCube.Invalid.input }
                    source = try PhotoLookConversion(camera: camera, filename: url.lastPathComponent, data: Data(contentsOf: url))
                } catch { self.error = error.localizedDescription }
            }
            .fileExporter(isPresented: $exporting, document: document,
                          contentType: LUTDocument.readableContentTypes[0], defaultFilename: "BOKKI-Photo-Look-\(input.rawValue).cube") { result in
                if case let .failure(failure) = result { error = failure.localizedDescription }
            }
            .alert(tr("파일 처리 실패"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button(tr("확인"), role: .cancel) {}
            } message: { Text(error ?? "") }
        }
    }

    private func preview(_ candidate: PhotoLookLUT) -> some View {
        let colors = PhotoLookChart.referenceColors(chart.photoLookFormat == .classic ? .classic : .one)
        let converted = colors.map { source?.cube.sample($0) ?? $0 }
        return VStack(alignment: .leading) {
            Text(tr("원본")).font(.caption)
            swatches(colors)
            if source != nil {
                Text("D-Log M → Rec.709").font(.caption)
                swatches(converted)
            }
            if input.camera == nil || source != nil {
                Text(tr("룩 적용")).font(.caption)
                swatches(converted.map(candidate.look))
            }
        }
    }

    private func swatches(_ colors: [Vec3]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 1), count: colors.count == 24 ? 6 : 8), spacing: 1) {
            ForEach(colors.indices, id: \.self) { index in
                Rectangle().fill(ColorSpec.encoded(colors[index], space: .rec709).color(in: .sRGB)).frame(height: 22)
            }
        }
    }
}
