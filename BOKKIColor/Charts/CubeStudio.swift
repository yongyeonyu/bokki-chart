import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

enum CubeMode: String, Identifiable {
    case pair, file
    var id: Self { self }
    var title: String { self == .pair ? tr("원본과 보정본으로 LUT 만들기") : tr("LUT를 차트로 변환") }
}

struct CubeStudio: View {
    let mode: CubeMode
    @Environment(\.dismiss) private var dismiss
    @Environment(CustomChartStore.self) private var store
    @State private var purchase = ChartPurchase.shared
    @State private var original: PhotosPickerItem?
    @State private var graded: PhotosPickerItem?
    @State private var first: CGImage?
    @State private var second: CGImage?
    @State private var cube: PhotoLookCube?
    @State private var fit: PhotoPairFit?
    @State private var profile = StoredPhotoCube.Profile.rec709
    @State private var format = PhotoLookFormat.one
    @State private var name = ""
    @State private var amount = 1.0
    @State private var before = false
    @State private var busy = false
    @State private var importing = false
    @State private var exporting = false
    @State private var error: String?
    @State private var identifier = "custom_" + UUID().uuidString

    private var chart: PatchChart? {
        guard let cube, purchase.unlocked, !busy else { return nil }
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return StoredPhotoCube(cube: cube, profile: profile, paired: mode == .pair)
            .chart(format: format, amount: amount, name: title.isEmpty ? mode.title : title, id: identifier)
    }

    var body: some View {
        NavigationStack {
            Form {
                if purchase.unlocked {
                    if mode == .pair { pairControls } else { fileControls }
                    if busy { ProgressView() }
                    if let chart { result(chart) }
                } else { ChartPurchaseControls() }
            }
            .navigationTitle(mode.title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("닫기")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("저장")) {
                        guard let chart else { return }
                        do { try store.saveCubeChart(chart); dismiss() } catch { self.error = error.localizedDescription }
                    }.disabled(chart == nil)
                }
            }
            .sheet(isPresented: $exporting) {
                if let chart { PhotoLookLUTView(chart: chart) }
            }
            .alert(tr("파일 처리 실패"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button(tr("확인"), role: .cancel) {}
            } message: { Text(error ?? "") }
        }
    }

    private func picker(_ label: String, _ item: Binding<PhotosPickerItem?>, _ image: CGImage?) -> some View {
        PhotosPicker(selection: item, matching: .images, preferredItemEncoding: .current) {
            VStack {
                if let image {
                    Image(decorative: image, scale: 1).resizable().scaledToFit().frame(height: 90)
                } else {
                    Image(systemName: "photo.badge.plus").font(.title).frame(height: 90)
                }
                Text(label).font(.subheadline)
            }.frame(maxWidth: .infinity)
        }.buttonStyle(.borderless)
    }

    private var pairControls: some View {
        Section {
            HStack {
                picker(tr("원본"), $original, first)
                picker(tr("보정본"), $graded, second)
            }
            .task(id: [original, graded]) { await analyze() }
            if let fit {
                Text(tr("강도 100% 기준 · 오차는 낮을수록 좋습니다. 색 영역은 512개 RGB 구간 중 관측된 비율입니다.")).font(.caption).foregroundStyle(.secondary)
                LabeledContent(tr("검증용 픽셀 평균 RGB 오차"), value: fit.meanError.formatted(.percent.precision(.fractionLength(1))))
                LabeledContent(tr("관측한 색 영역"), value: fit.coverage.formatted(.percent.precision(.fractionLength(1))))
            }
        } footer: {
            Text(tr("같은 구도의 원본과 보정본을 선택하세요. 사진에 없는 색은 추정합니다. 부분 보정과 입자는 재현되지 않습니다."))
        }
    }

    private func analyze() async {
        cube = nil; fit = nil; first = nil; second = nil; busy = true
        defer { if !Task.isCancelled { busy = false } }
        do {
            let a = try await original?.loadTransferable(type: Data.self)
            let b = try await graded?.loadTransferable(type: Data.self)
            try Task.checkCancellation()
            let previews = await Task.detached {
                (a.flatMap { PhotoChartExtractor.thumbnail($0) }, b.flatMap { PhotoChartExtractor.thumbnail($0) })
            }.value
            try Task.checkCancellation()
            first = previews.0; second = previews.1
            guard let a, let b else { return }
            let output = try await Task.detached(priority: .userInitiated) {
                try PhotoPairFit.fit(original: a, graded: b)
            }.value
            try Task.checkCancellation()
            guard purchase.unlocked else { return }
            fit = output; cube = output.cube; amount = 1; before = false
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }

    private var fileControls: some View {
        Section {
            Button { importing = true } label: { Label(tr("3D LUT 선택"), systemImage: "cube") }
                .disabled(busy)
            Picker(tr("입출력 색공간"), selection: $profile) {
                ForEach(StoredPhotoCube.Profile.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            if let cube { Text("\(cube.side)³ · .cube") }
        } footer: {
            Text(tr("입력과 출력 색공간이 같은 SDR .cube만 사용하세요. Log 변환이나 HDR LUT는 지원하지 않습니다."))
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { result in
            guard case let .success(url) = result else { return }
            busy = true; cube = nil
            Task {
                defer { busy = false }
                do {
                    let parsed = try await Task.detached(priority: .userInitiated) {
                        let scoped = url.startAccessingSecurityScopedResource()
                        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                        guard url.pathExtension.lowercased() == "cube",
                              let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                              size > 0, size < 32_000_000 else { throw PhotoLookCube.Invalid.input }
                        return try PhotoLookCube.parse(Data(contentsOf: url))
                    }.value
                    guard purchase.unlocked else { return }
                    cube = parsed; amount = 1; before = false
                    name = url.deletingPathExtension().lastPathComponent
                } catch { self.error = error.localizedDescription }
            }
        }
    }

    @ViewBuilder private func result(_ chart: PatchChart) -> some View {
        Section(tr("차트 미리보기")) {
            Picker(tr("차트 형식"), selection: $format) {
                ForEach(PhotoLookFormat.creationFormats) { Text($0.title).tag($0) }
            }.pickerStyle(.segmented)
            Picker(tr("전후 비교"), selection: $before) {
                Text(tr("적용 전 · 표준")).tag(true)
                Text(tr("룩 적용")).tag(false)
            }.pickerStyle(.segmented)
            PhotoLookPreview(chart: before ? PhotoLookChart.before(chart) : chart)
            if before { Text(tr("저장과 보내기에는 사진 룩이 적용됩니다.")).font(.caption) }
            HStack {
                Text(tr("룩 강도"))
                Slider(value: $amount, in: 0...1, step: 0.01)
                    .accessibilityLabel(tr("룩 강도")).onChange(of: amount) { _, _ in before = false }
                Text(amount, format: .percent.precision(.fractionLength(0))).monospacedDigit()
            }
        }
        Section(tr("전후 비교")) { PhotoComparisonView(chart: chart, initialImage: first) }
        Section {
            TextField(tr("차트 이름"), text: $name)
            Button(tr("LUT 검증 및 내보내기")) { exporting = true }
        } footer: { Text(tr("창작용 결과입니다. 색 측정이나 카메라 보정 기준으로 사용하지 마세요.")) }
    }
}
