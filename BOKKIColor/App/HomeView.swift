import SwiftUI
#if canImport(BOKKIBYOA)
import BOKKIBYOA
#endif

struct LegacyHomeView: View {
    @Environment(CustomChartStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var presented: ChartItem?
    @State private var showCheck = false
    @State private var calibrating = false
    @State private var showingPhotoChartImport = false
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

                        Button { showingPhotoChartImport = true } label: {
                            Label {
                                Text(tr("사진을 차트로 저장")).font(.subheadline.weight(.medium))
                            } icon: { Image(systemName: "photo.on.rectangle.angled") }
                        }
                        .accessibilityIdentifier("photoToChartButton")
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
                Button(tr("닫기")) { dismiss() }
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
        .sheet(isPresented: $showingPhotoChartImport) { PhotoChartImportView().environment(store) }
        .fullScreenCover(isPresented: $showingLooks) { LookChartScreen() }
        .sheet(isPresented: $showSettings) { SettingsView() }
        #if canImport(BOKKIBYOA)
        .sheet(isPresented: $showAgentSettings) {
            NavigationStack { ChartAgentView(login: nil, requestEntry: true) }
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

extension LegacyHomeView {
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

import SwiftUI

struct HomeView: View {
    @Environment(\.scenePhase) private var scenePhase
    #if canImport(BOKKIBYOA)
    private let allowAgentRequests = true
    @State private var surfacedAgentRequest: UUID?
    #endif
    @State private var store = CustomChartStore()
    @AppStorage("chart.home.selection") private var selection = "one"
    @AppStorage("chart.home.favorites") private var favorites = ""
    @State private var category: String? = nil
    @State private var search = ""
    @State private var full: ChartItem?
    @State private var looks = false
    @State private var settings = false
    private struct ShareSelection: Identifiable {
        let id = UUID()
        let items: [ChartItem]
    }
    @State private var pendingShare: ShareSelection?
    @State private var purchase = ChartPurchase.shared
    @State private var editing: PatchChart?
    @State private var importingChart = false
    @State private var shareError: String?
    @State private var tab = 0
    @State private var selectedIDs: Set<String> = []
    @State private var selecting = false
    @State private var photoCreate = false
    @State private var cubeMode: CubeMode?
    @State private var pendingPhotoShare: [ChartItem] = []
    @State private var lutChart: PatchChart?
    @State private var tools = false
    @State private var agentSettings = false

    private var one: ChartItem {
        ChartItem(id: "one", title: "BOKKI ONE CHART", subtitle: tr("룩 차트 촬영"), kind: .pattern(.hueWheel))
    }
    private var cats: [ChartCategory] { ChartCatalog.categories(custom: store.charts) }
    private var all: [ChartItem] { [one] + cats.flatMap(\.items) }
    private var current: ChartItem { all.first { $0.id == selection } ?? one }
    private var fav: Set<String> { Set(favorites.split(separator: "|").map(String.init)) }
    private func toggle(_ id: String) {
        var next = fav
        if next.contains(id) { next.remove(id) } else { next.insert(id) }
        favorites = next.sorted().joined(separator: "|")
    }
    private var visible: [ChartItem] {
        let list: [ChartItem]
        if !search.isEmpty { list = all }
        else if category == "favorites" { list = all.filter { fav.contains($0.id) } }
        else if category == "bokki" { list = [one] + cats.filter { $0.id == "combo" }.flatMap(\.items) }
        else if let category { list = cats.filter { $0.id == category }.flatMap(\.items) }
        else { list = all }
        return search.isEmpty ? list : list.filter { $0.title.localizedCaseInsensitiveContains(search) || $0.subtitle.localizedCaseInsensitiveContains(search) }
    }
    var body: some View {
        TabView(selection: $tab) {
            NavigationStack {
                List {
                    Section {
                        Group {
                            if current.id == "one" { Image("OneChart").resizable().scaledToFit() }
                            else { ChartPreview(item: current).environment(store).frame(height: 160).background(.black) }
                        }
                        .accessibilityIdentifier("chart.preview")
                        HStack {
                            Button { toggle(current.id) } label: { Image(systemName: fav.contains(current.id) ? "star.fill" : "star") }
                            Spacer()
                            Button { open(current) } label: { Label(tr("전체 화면으로 열기"), systemImage: "arrow.up.left.and.arrow.down.right") }
                                .accessibilityIdentifier("home.full")
                            Spacer()
                            Button { share([current]) } label: { Image(systemName: "square.and.arrow.up") }
                                .accessibilityLabel(tr("보내기")).accessibilityIdentifier("home.send")
                        }.buttonStyle(.borderless)
                    } header: { Text(current.title) }
                    Section {
                        ScrollView(.horizontal) {
                            HStack {
                                chip(nil, tr("전체"))
                                chip("favorites", tr("즐겨찾기"))
                                chip("bokki", "BOKKI")
                                ForEach(cats) { chip($0.id, $0.title) }
                            }
                        }.scrollIndicators(.hidden)
                    }
                    Section {
                        ForEach(visible) { item in
                            HStack {
                                Button {
                                    if selecting {
                                        if selectedIDs.contains(item.id) { selectedIDs.remove(item.id) } else { selectedIDs.insert(item.id) }
                                    } else { selection = item.id }
                                } label: {
                                    HStack {
                                        if selecting { Image(systemName: selectedIDs.contains(item.id) ? "checkmark.circle.fill" : "circle") }
                                        if item.id == "one" { Image("OneChart").resizable().scaledToFit().frame(width: 64, height: 42) }
                                        if item.id == "one" {
                                            VStack(alignment: .leading) { Text(item.title); Text(item.subtitle).font(.caption).foregroundStyle(.secondary) }
                                        } else { ChartRow(item: item) }
                                    }.frame(maxWidth: .infinity, alignment: .leading)
                                }.buttonStyle(.plain)
                                Button { share([item]) } label: { Image(systemName: "square.and.arrow.up") }.buttonStyle(.borderless)
                            }
                            .listRowBackground(current.id == item.id ? Color.accentColor.opacity(0.14) : nil)
                        }
                    }
                }
                .navigationTitle(purchase.unlocked ? "BOKKI Chart PRO" : "BOKKI Chart")
                .searchable(text: $search, prompt: tr("이름 또는 용도 검색"))
                .toolbar {
                    ToolbarItemGroup(placement: .topBarLeading) {
                        Button(selecting ? tr("완료") : tr("선택")) {
                            selecting.toggle()
                            if !selecting { selectedIDs.removeAll() }
                        }
                        if selecting {
                            Button(tr("보내기")) { share(all.filter { selectedIDs.contains($0.id) }) }.disabled(selectedIDs.isEmpty)
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { settings = true } label: { Image(systemName: "gearshape") }
                            .accessibilityLabel(tr("설정")).accessibilityIdentifier("home.settings")
                    }
                }
            }.tabItem { Label(tr("차트"), systemImage: "square.grid.2x2") }.tag(0)
            NavigationStack {
                List {
                    Button { photoCreate = true } label: {
                        ChartFeatureRow(icon: "photo.badge.plus", name: tr("사진으로 만들기"),
                                        detail: tr("사진의 색을 ONE CHART 또는 클래식 24로 저장"), premium: true)
                    }.buttonStyle(.plain)
                    Button { cubeMode = .pair } label: {
                        ChartFeatureRow(icon: "rectangle.on.rectangle", name: CubeMode.pair.title,
                                        detail: tr("같은 사진의 보정 전후를 비교해 색 변환 추정"), premium: true)
                    }.buttonStyle(.plain)
                    Button { cubeMode = .file } label: {
                        ChartFeatureRow(icon: "cube", name: CubeMode.file.title,
                                        detail: tr("기존 .cube를 ONE CHART 또는 Classic 24로 보기"), premium: true)
                    }.buttonStyle(.plain)
                    Button { editing = CustomChartEditor.blank() } label: { Label(tr("빈 커스텀 차트"), systemImage: "square.grid.3x3") }
                    Button { importingChart = true } label: { Label(tr("파일 가져오기"), systemImage: "folder") }
                    Button { tab = 0; selection = "one"; looks = true } label: { Label("BOKKI ONE CHART", systemImage: "viewfinder") }
                    NavigationLink {
                        StandardChartChoices(editing: $editing)
                    } label: { Label(tr("표준 차트"), systemImage: "swatchpalette") }
                }.navigationTitle(tr("만들기"))
            }.tabItem { Label(tr("만들기"), systemImage: "plus.circle") }.tag(1)
            NavigationStack {
                List {
                    if store.charts.isEmpty {
                        ContentUnavailableView {
                            Label(tr("저장된 차트가 없습니다"), systemImage: "square.stack.3d.up")
                        } actions: {
                            Button(tr("빈 커스텀 차트")) { editing = CustomChartEditor.blank() }.buttonStyle(.bordered)
                            Button { photoCreate = true } label: {
                                HStack { Text(tr("사진으로 만들기")); if !purchase.unlocked { ChartProBadge() } }
                            }.buttonStyle(.borderless)
                        }.listRowBackground(Color.clear)
                    }
                    ForEach(store.charts) { chart in
                        let item = ChartItem(chart)
                        VStack(alignment: .leading) {
                            ChartRow(item: item)
                            HStack {
                                Button(tr("열기")) { open(item) }
                                if chart.isPhotoLook {
                                    Button { lutChart = chart } label: { HStack { Text("LUT"); if !purchase.unlocked { ChartProBadge() } } }
                                } else {
                                    Button(tr("편집")) { editing = chart }
                                }
                                Spacer()
                                Button(tr("보내기")) { share([item]) }
                            }.buttonStyle(.borderless)
                        }
                    }
                }.navigationTitle(tr("내 작업"))
            }.tabItem { Label(tr("내 작업"), systemImage: "folder") }.tag(2)
            NavigationStack {
                List {
                    Button { tools = true } label: { Label(tr("기존 차트 도구"), systemImage: "square.grid.3x3") }
                        .accessibilityIdentifier("home.legacy")
                    NavigationLink { DisplayCheckView() } label: { Label(tr("디스플레이 점검"), systemImage: "display") }
                    Button { settings = true } label: { Label(tr("설정"), systemImage: "gearshape") }
                }.navigationTitle(tr("점검"))
            }.tabItem { Label(tr("점검"), systemImage: "checklist") }.tag(3)
        }
        .fullScreenCover(isPresented: $tools) { LegacyHomeView().environment(store) }
        #if canImport(BOKKIBYOA)
        .onOpenURL { url in
            if url.absoluteString == "bokki-byoa-chart://connect" { agentSettings = true }
        }
        .sheet(isPresented: $agentSettings) {
            NavigationStack { ChartAgentView(login: nil, requestEntry: true) }
        }
        .task(id: scenePhase == .active && allowAgentRequests) {
            guard scenePhase == .active, allowAgentRequests else { return }
            // Home and the approval sheet take turns polling. Never poll over an editor.
            for attempt in 0..<60 {
                guard !Task.isCancelled, scenePhase == .active, allowAgentRequests else { return }
                if attempt > 0 {
                    try? await Task.sleep(for: .seconds(5))
                    guard !Task.isCancelled, scenePhase == .active, allowAgentRequests else { return }
                }
                await surfaceAgentRequestIfReady()
            }
        }
        #endif
        .fullScreenCover(item: $full) { ChartScreen(item: $0).environment(store) }
        .fullScreenCover(isPresented: $looks) { OneChartDisplay(item: one).environment(store) }
        .sheet(isPresented: $settings) { SettingsView() }
        .sheet(item: $cubeMode) { CubeStudio(mode: $0).environment(store) }
        .sheet(isPresented: $photoCreate, onDismiss: {
            if !pendingPhotoShare.isEmpty {
                share(pendingPhotoShare)
                pendingPhotoShare = []
            }
        }) {
            PhotoChartImportView { chart in
                pendingPhotoShare = [ChartItem(chart)]
            }.environment(store)
        }
        .sheet(item: $lutChart) { PhotoLookLUTView(chart: $0) }
        .fileImporter(isPresented: $importingChart, allowedContentTypes: [.json, .commaSeparatedText, .plainText, .data]) { result in
            do { try store.importFile(result.get()) }
            catch { shareError = error.localizedDescription }
        }
        .sheet(item: $editing) { CustomChartEditor(chart: $0).environment(store) }
        .task { await purchase.start() }
        .sheet(item: $pendingShare) { selection in
            ChartSendView(pendingShare: selection.items).environment(store)
        }
        .alert(tr("보내기 실패"), isPresented: Binding(get: { shareError != nil }, set: { if !$0 { shareError = nil } })) {
            Button(tr("확인"), role: .cancel) {}
        } message: { Text(shareError ?? "") }
    }
    #if canImport(BOKKIBYOA)
    @MainActor private func surfaceAgentRequestIfReady() async {
        guard scenePhase == .active, allowAgentRequests, tab == 0,
              !agentSettings, !tools, full == nil, !looks, !settings,
              !photoCreate, cubeMode == nil, !importingChart, pendingShare == nil,
              editing == nil, lutChart == nil,
              let host = ChartDeviceAccount.host(),
              let device = try? ChartDeviceAccount.load(for: host),
              let data = UserDefaults.standard.data(forKey: "chart.offer." + device.id.uuidString),
              let offer = try? JSONDecoder().decode(ChartOffer.self, from: data),
              offer.proposal.command != surfacedAgentRequest else { return }
        do {
            guard let client = try await ChartLogin(connection: host, account: device.id).restored() else { return }
            let jobs = try await client.inbox()
            guard scenePhase == .active, tab == 0, !agentSettings, !tools,
                  full == nil, !looks, !settings, !photoCreate, cubeMode == nil,
                  !importingChart, pendingShare == nil, editing == nil,
                  lutChart == nil else { return }
            if jobs.contains(where: {
                $0.proposal == offer.proposal && ($0.phase == .accepted || $0.phase == .pending)
            }) {
                surfacedAgentRequest = offer.proposal.command
                agentSettings = true
            }
        } catch {
            // A failed read leaves the current home screen untouched.
        }
    }
    #endif

    private func chip(_ id: String?, _ title: String) -> some View {
        Button { category = id } label: {
            Text(title).font(.caption).padding(8)
                .background(category == id ? Color.accentColor.opacity(0.25) : Color.secondary.opacity(0.1), in: Capsule())
        }.buttonStyle(.plain)
    }
    private func open(_ item: ChartItem) {
        if item.id == "one" { looks = true } else { full = item }
    }
    private func share(_ items: [ChartItem]) {
        guard !items.isEmpty else { return }
        pendingShare = ShareSelection(items: items)
    }
}

private struct StandardChartChoices: View {
    @Binding var editing: PatchChart?
    var body: some View {
        List(ChartCatalog.referenceIDs.compactMap { ChartCatalog.references[$0] }.map(ChartItem.init)) { item in
            Button {
                if case let .patches(chart) = item.kind { editing = chart }
            } label: { ChartRow(item: item) }
        }.navigationTitle(tr("표준 차트"))
    }
}

private struct OneChartDisplay: View {
    let item: ChartItem
    @State private var sharing = false
    @State private var showControls = false
    @State private var touchLocked = false
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ZStack {
            GeometryReader { geometry in
                Image("OneChart").resizable().scaledToFit()
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
            }
            .background(Color.black)
            .contentShape(Rectangle())
            .onTapGesture { if !touchLocked { showControls.toggle() } }
            .ignoresSafeArea()
        }
        .overlay(alignment: .topTrailing) {
            if touchLocked {
                TouchUnlockControl { touchLocked = false; showControls = true }
            } else if showControls {
                HStack(spacing: 12) {
                    Button { touchLocked = true; showControls = false } label: { Image(systemName: "lock.open") }
                        .accessibilityLabel(tr("터치 잠금")).accessibilityIdentifier("chart.touch.lock")
                    Button { sharing = true } label: { Image(systemName: "square.and.arrow.up") }
                        .accessibilityLabel(tr("보내기")).accessibilityIdentifier("chart.send")
                    Button { dismiss() } label: { Image(systemName: "xmark.circle.fill") }
                        .accessibilityLabel(tr("닫기")).accessibilityIdentifier("chart.close")
                }.font(.title).foregroundStyle(.white).padding()
            }
        }
        .task(id: showControls) {
            guard showControls else { return }
            try? await Task.sleep(for: .seconds(2.5))
            if !Task.isCancelled { showControls = false }
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 40).onEnded { value in
                if !touchLocked, value.translation.height > 120,
                   abs(value.translation.width) < value.translation.height {
                    dismiss()
                }
            }
        )
        .statusBarHidden().persistentSystemOverlays(.hidden)
        .sheet(isPresented: $sharing) { ChartSendView(pendingShare: [item]) }
    }
}

private struct ChartPreview: View {
    let item: ChartItem
    @AppStorage(SettingsKey.outputSpace) private var space: OutputSpace = .displayP3
    var body: some View {
        switch item.kind {
        case let .patches(chart):
            PatchGridView(chart: chart, space: space, aspect: .physical, surround: .black)
        case let .pattern(kind):
            PatternView(kind: kind, space: space)
        case .slate:
            SlateView(space: space, aspect: .physical, showControls: false, onSelect: { _ in })
        }
    }
}
