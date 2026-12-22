import PhotosUI
import SwiftUI

struct PhotoChartImportView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(CustomChartStore.self) private var store
    @State private var purchase = ChartPurchase.shared
    @State private var selection: PhotosPickerItem?
    @State private var analysis: PhotoChartExtractor.Analysis?
    @State private var showBefore = false
    @State private var amount = 1.0
    private var palette: PatchChart? { analysis?.palette }
    @State private var paletteOnly = false
    @State private var format: PhotoLookFormat = .one
    @State private var name = ""
    @State private var loading = false
    @State private var failed = false
    var onShare: ((PatchChart) -> Void)? = nil

    private var chart: PatchChart? {
        guard let palette else { return nil }
        var result = PhotoLookChart.make(palette: palette, format: paletteOnly ? .legacy : format, areaSamples: analysis?.samples, amount: amount)
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        result.title = trimmed.isEmpty ? tr("사진 색상표") : trimmed
        return result
    }

    var body: some View {
        NavigationStack {
            Form {
                if purchase.unlocked {
                    Section {
                        PhotosPicker(selection: $selection, matching: .images, preferredItemEncoding: .current) {
                            VStack(spacing: 8) {
                                if let analysis {
                                    Image(decorative: analysis.thumbnail, scale: 1)
                                        .resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: 138)
                                        .accessibilityHidden(true)
                                }
                                Label(palette == nil ? tr("사진 선택") : tr("다른 사진 선택"), systemImage: "photo.on.rectangle")
                            }
                        }
                        if loading { ProgressView(tr("색 추출 중")) }
                        Picker(tr("결과"), selection: $paletteOnly) {
                            Text(tr("표준색에 룩 적용")).tag(false)
                            Text(tr("추출 팔레트")).tag(true)
                        }.pickerStyle(.segmented)
                        if !paletteOnly {
                            Picker(tr("차트 형식"), selection: $format) {
                                ForEach(PhotoLookFormat.creationFormats) { Text($0.title).tag($0) }
                            }.pickerStyle(.segmented)
                        }
                    } footer: {
                        Text(tr("표준 차트에 사진의 색조와 대비를 적용합니다. 추출 팔레트에는 사진 속 대표색만 표시합니다."))
                    }
                } else {
                    ChartPurchaseControls()
                }
                if purchase.unlocked, let chart {
                    Section(tr("차트 미리보기")) {
                        if !paletteOnly {
                            Picker(tr("전후 비교"), selection: $showBefore) {
                                Text(tr("적용 전 · 표준")).tag(true)
                                Text(tr("적용 후 · 사진 룩")).tag(false)
                            }.pickerStyle(.segmented)
                        }
                        PhotoLookPreview(chart: showBefore && !paletteOnly ? PhotoLookChart.before(chart) : chart)
                        if !paletteOnly {
                            VStack {
                                HStack {
                                    Text(tr("룩 강도"))
                                    Spacer()
                                    Text(amount, format: .percent.precision(.fractionLength(0))).monospacedDigit()
                                }
                                Slider(value: $amount, in: 0...1, step: 0.01)
                                    .accessibilityLabel(tr("룩 강도"))
                                    .onChange(of: amount) { _, _ in showBefore = false }
                            }
                        }
                        if showBefore && !paletteOnly {
                            Text(tr("저장과 보내기에는 사진 룩이 적용됩니다.")).font(.footnote)
                        }
                        if !paletteOnly {
                            PhotoComparisonView(chart: chart)
                                .id(selection)
                        }
                        TextField(tr("차트 이름"), text: $name)
                            .textInputAutocapitalization(.sentences)
                        Text(tr("창작용 결과입니다. 색 측정이나 카메라 보정 기준으로 사용하지 마세요."))
                            .font(.footnote).foregroundStyle(.secondary)
                        if let onShare {
                            Button(tr("보내기")) { onShare(chart); dismiss() }
                        }
                    }
                }
            }
            .navigationTitle(tr("사진을 차트로 저장"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("닫기")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("저장")) {
                        guard purchase.unlocked, let chart else { return }
                        store.save(chart)
                        dismiss()
                    }
                    .disabled(!purchase.unlocked || palette == nil || loading)
                }
            }
            .task(id: selection) {
                guard purchase.unlocked, let item = selection else { return }
                loading = true
                analysis = nil
                showBefore = false
                amount = 1
                defer { if !Task.isCancelled { loading = false } }
                guard let data = try? await item.loadTransferable(type: Data.self), !Task.isCancelled else {
                    if !Task.isCancelled { failed = true }
                    return
                }
                let result = await Task.detached(priority: .userInitiated) {
                    PhotoChartExtractor.analyze(from: data, title: tr("사진 색상표"), maxColors: 32)
                }.value
                guard !Task.isCancelled, purchase.unlocked else { return }
                if let result { analysis = result; name = result.palette.title; paletteOnly = false }
                else { failed = true }
            }
            .alert(tr("사진을 차트로 만들 수 없습니다"), isPresented: $failed) {
                Button(tr("확인"), role: .cancel) {}
            } message: { Text(tr("다른 사진을 선택해 주세요.")) }
        }
    }
}
