import SwiftUI
import UIKit

enum ChartSendDestination: String, CaseIterable, Identifiable {
    case files, cam, filter
    var id: Self { self }
    var title: String {
        switch self {
        case .files: tr("파일 공유")
        case .cam: "BOKKI CAM"
        case .filter: "BOKKI Filter"
        }
    }
}

enum ChartSendPurpose: String, Equatable {
    case oc06Reference, photoLook, other
    init(_ item: ChartItem) {
        if item.id == "one" { self = .oc06Reference }
        else if case let .patches(chart) = item.kind, chart.isPhotoLook { self = .photoLook }
        else { self = .other }
    }
    func metadata(item: ChartItem, destination: ChartSendDestination, requestID: UUID) -> ChartSendPNG {
        let layout: String
        let source: String
        switch self {
        case .oc06Reference:
            layout = "OC-06"; source = "officialReference"
        case .photoLook:
            if case let .patches(chart) = item.kind {
                layout = chart.photoLookFormat?.rawValue ?? "legacy"
            } else { layout = "legacy" }
            source = "photoPalette"
        case .other:
            switch item.kind {
            case .patches(let chart):
                layout = chart.layoutRects == nil ? "\(chart.columns)x\(chart.rows)" : "customLayout"
                source = ChartCatalog.referenceIDs.contains(chart.id) ? "catalog" : "chart"
            case .pattern(let kind):
                layout = kind.rawValue; source = "chart"
            case .slate:
                layout = "slate"; source = "chart"
            }
        }
        return ChartSendPNG(requestID: requestID, destination: destination.rawValue, chartID: item.id,
                            layout: layout, source: source, purpose: rawValue)
    }
    var title: String {
        switch self {
        case .oc06Reference: tr("OC-06 기준표 · 실제 기준 촬영 필요")
        case .photoLook: tr("사진 기반 룩 · 측정 프로파일 아님")
        case .other: tr("일반 차트 파일")
        }
    }
}

struct ChartSendView: View {
    let pendingShare: [ChartItem]
    @Environment(CustomChartStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var purchase = ChartPurchase.shared
    @State private var destination = ChartSendDestination.files
    @State private var pickerStatus: String?
    @State private var lutChart: PatchChart?
    private struct ExportBatch: Identifiable {
        let id = UUID()
        let urls: [URL]
    }
    @State private var sharing: ExportBatch?
    @State private var temporaryFiles: [URL] = []
    @State private var exportFormat = ChartExportFormat.basic
    @State private var printOptions = ChartPrintOptions()
    @State private var shareError: String?
    private func supports(_ format: ChartExportFormat) -> Bool {
        switch format {
        case .basic, .high: return true
        case .pdf: return destination == .files
        case .values:
            return destination == .files && pendingShare.allSatisfy {
                if case .patches = $0.kind { return $0.id != "one" }
                return false
            }
        }
    }
    var body: some View {
        NavigationStack {
            List {
                ForEach(pendingShare) { item in
                    if item.id == "one" {
                        Image("OneChart").resizable().scaledToFit()
                    } else { ChartRow(item: item) }
                }
                Section {
                    Picker(tr("대상"), selection: $destination) {
                        ForEach(ChartSendDestination.allCases) { Text($0.title).tag($0) }
                    }
                    if destination != .files {
                        Text(tr("직접 수신·미리보기·승인·적용을 확인할 수 없습니다. 아래 파일 공유를 이용하세요."))
                        ForEach(pendingShare) { item in
                            Text(ChartSendPurpose(item).title).font(.caption)
                        }
                        if pendingShare.count == 1, case let .patches(chart) = pendingShare[0].kind, chart.isPhotoLook {
                            Button { lutChart = chart } label: { HStack { Text(tr("LUT 검증 및 내보내기")); if !purchase.unlocked { ChartProBadge() } } }
                            Text(tr("내보낸 .cube를 대상 앱에서 직접 가져오세요.")).font(.caption)
                        }
                        if destination == .filter {
                            Button(tr("Filter 사진 선택기 열기")) {
                                openURL(LookHandoff.filterURL) { accepted in
                                    pickerStatus = accepted ? tr("사진 선택기 열기 요청을 보냈습니다. 차트 파일은 전달되지 않았습니다.") : tr("Filter를 열 수 없습니다.")
                                }
                            }
                            Text(tr("사진 선택기에서는 차트 데이터가 전달되지 않습니다.")).font(.caption)
                            if let pickerStatus { Text(pickerStatus).font(.caption) }
                        }
                    }
                }
                Section(tr("출력 형식")) {
                    ForEach(ChartExportFormat.allCases) { format in
                        if supports(format) {
                            Button { exportFormat = format } label: {
                                HStack(spacing: 8) {
                                    ChartFeatureRow(icon: format.icon, name: format.shortName, detail: format.note,
                                                    premium: format.requiresPurchase)
                                    if format == .basic && !purchase.unlocked {
                                        Text(tr("무료")).font(.caption.bold()).foregroundStyle(.secondary)
                                    }
                                    Image(systemName: format == exportFormat ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(format == exportFormat ? Color.teal : Color.secondary)
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityIdentifier("send.format." + format.rawValue)
                                .accessibilityAddTraits(exportFormat == format ? .isSelected : [])
                        }
                    }
                    if exportFormat.requiresPurchase && !purchase.unlocked {
                        NavigationLink { ChartProPage() } label: {
                            Label(tr("PRO로 잠금 해제"), systemImage: "lock.open").font(.headline)
                        }
                    }
                }
                Section {
                    if exportFormat == .pdf {
                        Toggle("A3", isOn: $printOptions.a3)
                        Toggle(tr("가로"), isOn: $printOptions.landscape)
                        Stepper("\(tr("여백")) \(Int(printOptions.marginMM)) mm", value: $printOptions.marginMM, in: 0...40)
                        ForEach(pendingShare) { item in
                            let rect = ChartExport.fit(item, in: printOptions.chartArea)
                            ZStack {
                                Rectangle().fill(.white)
                                GeometryReader { geo in
                                    let scale = geo.size.width / printOptions.page.width
                                    Rectangle().stroke(.gray, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                                        .frame(width: printOptions.printable.width * scale, height: printOptions.printable.height * scale)
                                        .position(x: printOptions.printable.midX * scale, y: printOptions.printable.midY * scale)
                                    if let preview = printPreview(item) {
                                        Image(uiImage: preview).resizable()
                                            .frame(width: rect.width * scale, height: rect.height * scale)
                                            .position(x: rect.midX * scale, y: rect.midY * scale)
                                    }
                                }
                            }.aspectRatio(printOptions.page.width / printOptions.page.height, contentMode: .fit)
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel(item.title)
                                .accessibilityIdentifier("send.paper." + item.id)
                              .overlay(Rectangle().stroke(.secondary, lineWidth: 1))
                            Text("\(item.title) · \(rect.width / ChartPrintOptions.pointsPerMM, specifier: "%.1f") × \(rect.height / ChartPrintOptions.pointsPerMM, specifier: "%.1f") mm")
                            if case let .patches(chart) = item.kind, item.id != "one", !chart.isPhotoLook {
                                if let patch = PatchLayout(chart: chart, in: rect.size, aspect: .physical).rects.first {
                                    Text("\(tr("첫 패치")) · \(patch.width / ChartPrintOptions.pointsPerMM, specifier: "%.1f") × \(patch.height / ChartPrintOptions.pointsPerMM, specifier: "%.1f") mm")
                                }
                            }
                        }
                        Text(tr("실제 크기 100%로 인쇄하세요."))
                    } else if exportFormat == .values, pendingShare.contains(where: {
                        if case let .patches(chart) = $0.kind { return chart.storedCube != nil }
                        return false
                    }) {
                        Text(tr("이 JSON에는 차트 색상과 전체 LUT가 포함됩니다."))
                    } else if exportFormat != .values {
                        ForEach(pendingShare) { item in
                            let dimensions = ChartExport.size(item, longSide: exportFormat == .basic ? 1280 : 4096)
                            Text(verbatim: "\(item.title) · \(Int(dimensions.width)) × \(Int(dimensions.height)) px")
                        }
                        if exportFormat == .basic && pendingShare.contains(where: { item in
                            guard case let .pattern(kind) = item.kind else { return false }
                            return [.siemensStar, .slantedEdge, .linePairs, .usaf1951, .iso12233].contains(kind)
                        }) {
                            Text(tr("해상력 패턴의 기본 파일은 미리보기용입니다."))
                        }
                    }
                    if !exportFormat.requiresPurchase || purchase.unlocked {
                        Button(destination == .files ? (exportFormat == .basic && !purchase.unlocked ? tr("무료로 보내기") : tr("보내기")) : tr("파일로 공유")) {
                            prepareShare(pendingShare)
                        }
                    }
                }
            }.navigationTitle(tr("보내기"))
            .toolbar { Button(tr("닫기")) { dismiss() } }
            .onChange(of: destination) { _, _ in
                pickerStatus = nil
                exportFormat = .basic
            }
        }

        .sheet(item: $lutChart) { PhotoLookLUTView(chart: $0) }
        .sheet(item: $sharing, onDismiss: {
            for url in temporaryFiles { try? FileManager.default.removeItem(at: url) }
            temporaryFiles = []
        }) { batch in
            ActivityFiles(urls: batch.urls)
        }
        .alert(tr("보내기 실패"), isPresented: Binding(get: { shareError != nil }, set: { if !$0 { shareError = nil } })) {
            Button(tr("확인"), role: .cancel) {}
        } message: { Text(shareError ?? "") }
    }
    private func printPreview(_ item: ChartItem) -> UIImage? {
        let size = ChartExport.size(item, longSide: 800)
        var succeeded = true
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1 // Bound each list thumbnail to 800 pixels even on 3x screens.
        let image = UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            do {
                try ChartExport.draw(item, in: CGRect(origin: .zero, size: size),
                                     context: renderer.cgContext, store: store)
            } catch {
                succeeded = false
            }
        }
        return succeeded ? image : nil
    }
    private func prepareShare(_ items: [ChartItem]) {
        guard !items.isEmpty, sharing == nil else { return }
        do {
            var files: [URL] = []
            do {
                let requestID = UUID()
                for item in items {
                    var data = try ChartExport.data(item, format: exportFormat, printOptions: printOptions,
                                                    unlocked: purchase.unlocked, store: store)
                    if destination != .files {
                        guard exportFormat == .basic || exportFormat == .high else { throw CocoaError(.fileWriteUnsupportedScheme) }
                        data = try ChartSendPurpose(item).metadata(item: item, destination: destination,
                                                                     requestID: requestID).attaching(to: data)
                    }
                    let ext = exportFormat == .pdf ? "pdf" : exportFormat == .values ? "json" : "png"
                    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "." + ext)
                    try data.write(to: url, options: .atomic)
                    files.append(url)
                }
                temporaryFiles = files
                sharing = ExportBatch(urls: files)
            } catch {
                for url in files { try? FileManager.default.removeItem(at: url) }
                throw error
            }
        } catch { shareError = error.localizedDescription }
    }
}

private struct ActivityFiles: UIViewControllerRepresentable {
    let urls: [URL]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: urls, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

private extension ChartExportFormat {
    var icon: String {
        switch self {
        case .basic: "photo"
        case .high: "photo.on.rectangle"
        case .pdf: "printer"
        case .values: "number.square"
        }
    }
    var shortName: String {
        switch self {
        case .basic: tr("기본 PNG")
        case .high: tr("고화질 PNG")
        case .pdf: tr("인쇄용 PDF")
        case .values: tr("색상 수치 JSON")
        }
    }
    var note: String {
        switch self {
        case .basic: tr("긴 변 1,280px · sRGB · 8비트")
        case .high: tr("긴 변 4,096px · sRGB · 8비트")
        case .pdf: tr("A4·A3 · 용지 방향과 여백 조절")
        case .values: tr("패치별 원본 색상 값")
        }
    }
}
