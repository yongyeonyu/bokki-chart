import SwiftUI

struct HomeView: View {
    @State private var store = CustomChartStore()
    @State private var presented: ChartItem?
    @State private var showCheck = false
    @State private var calibrating = false
    @State private var showingReference = false
    @State private var showingLooks = false
    @State private var showSettings = false
    @State private var showAgentSettings = false
    @State private var importing = false
    @State private var importError: String?
    @State private var renaming: PatchChart?
    @State private var renameText = ""
    @State private var deleting: PatchChart?
    @State private var searchText = ""
    @State private var selectedCategoryID: String?
    @AppStorage(SettingsKey.shootModeOn) private var shootModeOn = false

    /// Ids of every built-in chart; tuned charts filed under one of these are shown nested under it.
    private static let builtInIDs = Set(ChartCatalog.categories(custom: []).flatMap { $0.items.map(\.id) })

    /// Imported charts, plus tuned charts whose original is no longer in the catalog.
    private var looseCustom: [PatchChart] {
        store.charts.filter { $0.baseID.map { !Self.builtInIDs.contains($0) } ?? true }
    }

    private var categories: [ChartCategory] { ChartCatalog.categories(custom: looseCustom) }

    private var filteredCategories: [ChartCategory] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return categories.compactMap { cat in
            // When searching, search across all categories even if a chip filter was active.
            if query.isEmpty, let selectedCategoryID, cat.id != selectedCategoryID { return nil }
            guard !query.isEmpty else { return cat }
            if cat.title.localizedCaseInsensitiveContains(query) { return cat }
            let matchingItems = cat.items.filter { item in
                item.title.localizedCaseInsensitiveContains(query)
                    || item.subtitle.localizedCaseInsensitiveContains(query)
                    || store.children(of: item.id).contains {
                        $0.title.localizedCaseInsensitiveContains(query)
                            || $0.subtitle.localizedCaseInsensitiveContains(query)
                    }
            }
            guard !matchingItems.isEmpty else { return nil }
            var copy = cat
            copy.items = matchingItems
            return copy
        }
    }

    #if DEBUG
    /// App Store previews: `-demoTour YES` scrolls the list and walks through the main screens on its own.
    private func demoTour(_ proxy: ScrollViewProxy) async {
        guard UserDefaults.standard.bool(forKey: "demoTour") else { return }
        let all = categories.flatMap(\.items)
        func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
        await pause(1.5)
        withAnimation(.easeInOut(duration: 1.4)) { proxy.scrollTo("hdr-hue", anchor: .top) }
        await pause(1.6)
        withAnimation(.easeInOut(duration: 1.2)) { proxy.scrollTo("hdr-slate", anchor: .top) }
        await pause(1.4)
        showCheck = true; await pause(2.8); showCheck = false; await pause(0.9)
        calibrating = true; await pause(3.2); calibrating = false; await pause(0.9)
        for id in ["slate", "cc24_after2014", "hue_wheel", "star"] {
            presented = all.first { $0.id == id }; await pause(2.6); presented = nil; await pause(0.9)
        }
    }
    #endif

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            List {
                if searchText.isEmpty {
                    Section {
                        Button { showingLooks = true } label: { LookChartBanner() }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("look.start")
                            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 6, trailing: 16))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)

                        HStack(spacing: ChartDesign.Space.xs) {
                            Button { showCheck = true } label: {
                                VStack(alignment: .leading, spacing: ChartDesign.Space.xxs) {
                                    HStack {
                                        Image(systemName: "checklist")
                                            .font(.headline)
                                        Spacer()
                                        if shootModeOn {
                                            Circle()
                                                .fill(Color.orange)
                                                .frame(width: 8, height: 8)
                                        }
                                    }
                                    Text(tr("디스플레이 점검"))
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text(shootModeOn ? tr("촬영 모드 켜짐") : tr("True Tone · 밝기 확인"))
                                        .font(.caption)
                                        .foregroundStyle(shootModeOn ? .orange : .secondary)
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                                .padding(ChartDesign.Space.sm)
                                .chartCard()
                            }
                            .buttonStyle(.plain)

                            Button { calibrating = true } label: {
                                VStack(alignment: .leading, spacing: ChartDesign.Space.xxs) {
                                    HStack {
                                        Image(systemName: "camera.aperture")
                                            .font(.headline)
                                        Spacer()
                                    }
                                    Text(tr("BOKKI CAM"))
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text(tr("무선 캘리브레이션"))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                                .padding(ChartDesign.Space.sm)
                                .chartCard()
                            }
                            .buttonStyle(.plain)
                        }
                        .listRowInsets(EdgeInsets(top: ChartDesign.Space.xxs, leading: ChartDesign.Space.md, bottom: ChartDesign.Space.xxs, trailing: ChartDesign.Space.md))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)

                        Button { showingReference = true } label: {
                            Label {
                                Text(tr("BOKKI Filter용 차트")).font(.subheadline.weight(.medium))
                            } icon: { Image(systemName: "square.grid.3x2") }
                        }
                        .accessibilityIdentifier("chartForBokkiFilterButton")
                    }

                    Section {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: ChartDesign.Space.xs) {
                                categoryChip(id: nil, title: tr("전체"))
                                ForEach(categories) { cat in
                                    categoryChip(id: cat.id, title: cat.title)
                                }
                            }
                            .padding(.vertical, ChartDesign.Space.xxs)
                        }
                        .listRowInsets(EdgeInsets(top: 0, leading: ChartDesign.Space.md, bottom: 0, trailing: ChartDesign.Space.md))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    }
                }

                if filteredCategories.isEmpty {
                    ContentUnavailableView.search(text: searchText)
                        .listRowBackground(Color.clear)
                } else {
                    ForEach(filteredCategories) { cat in
                        Section {
                            ForEach(cat.items) { item in
                                if cat.id == "custom", let chart = looseCustom.first(where: { $0.id == item.id }) {
                                    customRow(chart, nested: false)
                                } else {
                                    Button { presented = item } label: { ChartRow(item: item) }
                                    // Tuned copies sit under their original, like a folder.
                                    ForEach(store.children(of: item.id)) { customRow($0, nested: true) }
                                }
                            }
                            if cat.id == "custom" {
                                Button { importing = true } label: { Label(tr("CSV / CGATS 파일 가져오기"), systemImage: "plus") }
                            }
                        } header: {
                            Label(cat.title, systemImage: cat.symbol).id("hdr-" + cat.id)
                        } footer: {
                            Text(cat.summary)
                        }
                    }
                }
                if searchText.isEmpty && selectedCategoryID == nil {
                    Section(tr("데이터 출처")) {
                        Text(tr("X-Rite (2016) ColorChecker Classic/SG 공식 사양, BabelColor 평균값, Image Engineering TE226 V2 — colour-science 데이터셋(BSD-3) 경유. Monk Skin Tone Scale © Google, CC BY 4.0. ColorChecker는 X-Rite/Calibrite의 상표이며 본 앱은 호환 레퍼런스 값을 표시합니다. 'BOKKI 참고값' 표기는 자체 정의값입니다."))
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("BOKKI Chart")
            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .automatic), prompt: tr("차트 검색"))
            .toolbar {
                Button { showSettings = true } label: { Image(systemName: "gearshape") }
                    .accessibilityIdentifier("chart.settings")
            }
            #if DEBUG
            .task { await demoTour(proxy) }
            #endif
            }
        }
        .fullScreenCover(item: $presented) { ChartScreen(item: $0).environment(store) }
        #if DEBUG
        // App Store captures: `-openChart <id>` opens that chart at launch.
        .onAppear {
            guard let id = UserDefaults.standard.string(forKey: "openChart") else { return }
            presented = categories.flatMap(\.items).first { $0.id == id }
        }
        #endif
        .sheet(isPresented: $showCheck) { DisplayCheckView() }
        .fullScreenCover(isPresented: $calibrating) { CalibrationScreen().environment(store) }
        .fullScreenCover(isPresented: $showingReference) { ReferenceChartScreen() }
        .fullScreenCover(isPresented: $showingLooks) { LookChartScreen() }
        .sheet(isPresented: $showSettings) { SettingsView() }
        #if canImport(BOKKIBYOA)
        .sheet(isPresented: $showAgentSettings) {
            NavigationStack { ChartAgentView(login: nil) }
        }
        .onOpenURL { url in
            // This address only opens settings. It grants no connection or task approval.
            guard url.absoluteString == "bokki-byoa-chart://connect" else { return }
            showAgentSettings = true
        }
        #endif
        .fileImporter(isPresented: $importing, allowedContentTypes: [.commaSeparatedText, .plainText, .text, .data]) { result in
            do {
                let url = try result.get()
                try store.importFile(url)
            } catch {
                importError = error.localizedDescription
            }
        }
        .alert(tr("이름 변경"), isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField(tr("이름"), text: $renameText)
            Button(tr("저장")) {
                let name = renameText.trimmingCharacters(in: .whitespaces)
                if let id = renaming?.id, !name.isEmpty { store.rename(id: id, to: name) }
                renaming = nil
            }
            Button(tr("취소"), role: .cancel) { renaming = nil }
        }
        .confirmationDialog(tr("이 커스텀 체커를 삭제할까요?"), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible) {
            Button(tr("삭제"), role: .destructive) {
                if let id = deleting?.id { store.remove(id: id) }
                deleting = nil
            }
            Button(tr("취소"), role: .cancel) { deleting = nil }
        } message: {
            Text(deleting?.title ?? "")
        }
        .alert(tr("가져오기 실패"), isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })) {
            Button(tr("확인"), role: .cancel) {}
        } message: { Text(importError ?? "") }
    }
}

extension HomeView {
    @ViewBuilder
    fileprivate func categoryChip(id: String?, title: String) -> some View {
        let selected = selectedCategoryID == id
        Button {
            withAnimation(.easeInOut(duration: 0.15)) {
                selectedCategoryID = selected && id != nil ? nil : id
            }
        } label: {
            Text(title)
                .font(.caption.weight(.medium))
                .padding(.horizontal, ChartDesign.Space.sm)
                .padding(.vertical, 6)
                .background(selected ? Color.accentColor : Color(.secondarySystemGroupedBackground), in: Capsule())
                .foregroundStyle(selected ? Color(uiColor: .systemBackground) : .primary)
                .overlay(Capsule().strokeBorder(ChartDesign.hairline, lineWidth: selected ? 0 : 1))
        }
        .buttonStyle(.plain)
    }

    /// A saved custom chart: tap to open, trailing menu to edit colours, rename or delete.
    @ViewBuilder
    fileprivate func customRow(_ chart: PatchChart, nested: Bool) -> some View {
        HStack(spacing: ChartDesign.Space.xs) {
            Button { presented = ChartItem(chart) } label: {
                HStack(spacing: ChartDesign.Space.xs) {
                    if nested {
                        Image(systemName: "arrow.turn.down.right").foregroundStyle(.secondary).font(.footnote)
                    }
                    ChartRow(item: ChartItem(chart))
                }
            }
            .buttonStyle(.plain)
            Spacer(minLength: 0)
            Menu {
                Button { presented = ChartItem(chart) } label: { Label(tr("색상 편집"), systemImage: "slider.horizontal.3") }
                Button { renameText = chart.title; renaming = chart } label: { Label(tr("이름 변경"), systemImage: "pencil") }
                Button(role: .destructive) { deleting = chart } label: { Label(tr("삭제"), systemImage: "trash") }
            } label: {
                Image(systemName: "ellipsis.circle").font(.title3).frame(width: 36, height: 36)
            }
            .buttonStyle(.borderless)
        }
        .padding(.leading, nested ? ChartDesign.Space.lg : 0)
    }
}

struct ChartRow: View {
    let item: ChartItem
    @AppStorage(SettingsKey.outputSpace) private var space: OutputSpace = .displayP3

    var body: some View {
        HStack(spacing: ChartDesign.Space.sm) {
            thumbnail
                .frame(width: 64, height: 42)
                .chartHairlineShape(radius: ChartDesign.Radius.sm)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.body.weight(.medium)).foregroundStyle(.primary)
                Text(item.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 0)
            if case let .patches(chart) = item.kind {
                Text("\(chart.patches.count)p")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .overlay(RoundedRectangle(cornerRadius: ChartDesign.Radius.sm, style: .continuous).strokeBorder(ChartDesign.hairline, lineWidth: 1))
            }
        }
    }

    @ViewBuilder
    private var thumbnail: some View {
        switch item.kind {
        case let .patches(chart):
            PatchGridView(chart: chart, space: space, aspect: .fill, surround: .black).allowsHitTesting(false)
        case .slate:
            PatchGridView(chart: ChartCatalog.cc24, space: space, aspect: .fill, surround: .black).allowsHitTesting(false)
        case let .pattern(kind):
            PatternView(kind: kind, space: space).allowsHitTesting(false)
        }
    }
}
