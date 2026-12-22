import SwiftUI

/// Full-screen chart presenter. Controls and overlays show on tap and hide 2.5 s later.
/// Tapping a patch while they are visible opens its values.
struct ChartScreen: View {
    let item: ChartItem
    @Environment(\.dismiss) private var dismiss
    @AppStorage(SettingsKey.outputSpace) private var space: OutputSpace = .displayP3
    @AppStorage(SettingsKey.aspect) private var aspectRaw = AspectMode.physical.rawValue
    @AppStorage(SettingsKey.surround) private var surroundRaw = Surround.black.rawValue
    @AppStorage(SettingsKey.lockBrightness) private var lockBrightness = true
    @AppStorage(SettingsKey.sequenceInterval) private var interval = 2.0
    @AppStorage(SettingsKey.autoRotate) private var autoRotate = true

    @State private var lock = DisplayLock()
    @State private var showControls = false
    @State private var touchLocked = false
    @State private var showLabels = false
    @State private var selected: Patch?
    @State private var sequence = false
    @State private var seqIndex = 0
    @State private var seqPaused = false
    /// Editable copy of the chart; differs from the item's chart once a patch is tuned.
    @State private var working: PatchChart?
    @State private var saving = false
    @State private var saveName = ""
    @State private var savedNotice = false
    /// Pending auto-hide; replaced on every interaction.
    @State private var hideTask: Task<Void, Never>?
    /// True while the display settings sheet is open; the controls stay up until it closes.
    @State private var settingsOpen = false
    @State private var shareOpen = false
    @Environment(CustomChartStore.self) private var store

    private var originalChart: PatchChart? { if case let .patches(c) = item.kind { c } else { nil } }
    private var isTuned: Bool { working != nil && working != originalChart }

    private var aspect: AspectMode { AspectMode(rawValue: aspectRaw) ?? .physical }
    private var surround: Surround { Surround(rawValue: surroundRaw) ?? .black }

    var body: some View {
        ZStack {
            chartContent
                // The slate keeps inside the safe area (rounded corners, camera housing, keyboard).
                .ignoresSafeArea(item.kind == .slate ? SafeAreaRegions() : .all)
                .contentShape(Rectangle())
                .onTapGesture { handleTap(nil) }
            if touchLocked {
                TouchUnlockControl { touchLocked = false; reveal() }
            } else if showControls {
                controls
                if !lock.warnings.isEmpty { warningBadge }
            }
        }
        .simultaneousGesture(
            // Swipe down to close; a mostly vertical drag of at least 120 pt.
            DragGesture(minimumDistance: 40).onEnded { v in
                if !touchLocked, v.translation.height > 120, abs(v.translation.width) < v.translation.height { dismiss() }
            }
        )
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .onAppear {
            if working == nil { working = originalChart }
            lock.start(lockBrightness: lockBrightness)
            hideNow()
        }
        .onDisappear {
            hideTask?.cancel()
            lock.stop()
        }
        .onChange(of: selected) { _, new in if new == nil { reveal() } }
        .onChange(of: saving) { _, now in if !now { reveal() } }
        .onChange(of: settingsOpen) { _, open in if !open { reveal() } }
        .sheet(isPresented: $shareOpen, onDismiss: { reveal() }) {
            ChartSendView(pendingShare: [working.map(ChartItem.init) ?? item])
        }
        .sheet(isPresented: $settingsOpen) { displaySettings }
        .sheet(item: $selected) { patch in
            detail(for: patch).presentationDetents([.medium, .large]).presentationBackground(Color(.systemBackground))
        }
        .alert(tr("커스텀 체커로 저장"), isPresented: $saving) {
            TextField(tr("이름"), text: $saveName)
            if originalChart?.id.hasPrefix("custom_") == true {
                Button(tr("덮어쓰기")) { save(overwrite: true) }
            }
            Button(tr("새로 저장")) { save(overwrite: false) }
            Button(tr("취소"), role: .cancel) {}
        } message: {
            Text(tr("튜닝한 색상을 커스텀 체커 목록에 저장합니다. 원본(기본값)은 그대로 유지됩니다."))
        }
    }

    @ViewBuilder
    private var chartContent: some View {
        switch item.kind {
        case let .patches(base):
            let chart = working ?? base
            if chart.isPhotoLook {
                PhotoLookPreview(chart: chart)
            } else if sequence {
                SequenceView(chart: chart, space: space, index: $seqIndex, paused: seqPaused, interval: interval)
            } else {
                GeometryReader { geo in
                    let portrait = geo.size.height > geo.size.width
                    let shown = autoRotate && portrait && chart.isLandscape ? chart.rotatedClockwise : chart
                    PatchGridView(chart: shown, space: space, aspect: aspect, surround: surround, showLabels: showLabels) { patch in
                        handleTap(patch)
                    }
                }
            }
        case let .pattern(kind):
            PatternView(kind: kind, space: space)
        case .slate:
            SlateView(space: space, aspect: aspect, showControls: showControls) { p in
                handleTap(p)
            }
        }
    }

    @ViewBuilder
    private func detail(for patch: Patch) -> some View {
        if let idx = working?.patches.firstIndex(where: { $0.id == patch.id }) {
            PatchDetailView(patch: Binding(get: { working?.patches[idx] ?? patch }, set: { working?.patches[idx] = $0 }),
                            original: originalChart?.patches[idx], editable: true)
        } else {
            PatchDetailView(patch: .constant(patch))
        }
    }

    private func save(overwrite: Bool) {
        guard var chart = working, let base = originalChart else { return }
        let name = saveName.trimmingCharacters(in: .whitespaces)
        chart.title = name.isEmpty ? base.title + tr(" (튜닝)") : name
        if !overwrite {
            chart.id = "custom_\(UUID().uuidString)"
            chart.subtitle = String(format: tr("튜닝 · 기본: %@"), base.title)
            chart.source = String(format: tr("BOKKI 튜닝 (기본값: %@)"), base.source.isEmpty ? base.title : base.source)
            chart.patches = chart.patches.map { var p = $0; p.id = UUID(); return p }
            // Tuning a tuned copy still files it under the original built-in chart.
            chart.baseID = base.baseID ?? (base.id.hasPrefix("custom_") ? nil : base.id)
        }
        store.save(chart)
        savedNotice = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { savedNotice = false }
    }

    /// Shows the controls and hides them again 2.5 s after the last interaction.
    private func reveal() {
        withAnimation(.easeInOut(duration: 0.15)) { showControls = true }
        scheduleHide()
    }

    private func hideNow() {
        hideTask?.cancel()
        withAnimation(.easeInOut(duration: 0.15)) { showControls = false }
    }

    /// Hides after 2.5 s, unless a sheet, alert or the settings menu is open.
    private func scheduleHide() {
        hideTask?.cancel()
        guard !settingsOpen, selected == nil, !saving else { return }
        hideTask = Task {
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled else { return }
            hideNow()
        }
    }

    private func handleTap(_ patch: Patch?) {
        guard !touchLocked else { return }
        guard let patch else {
            if showControls { hideNow() } else { reveal() }
            return
        }
        if showControls {
            hideTask?.cancel()
            selected = patch
        } else {
            reveal()
        }
    }

    private var isPatches: Bool {
        if case let .patches(chart) = item.kind { !chart.isPhotoLook } else { false }
    }

    private var controls: some View {
        VStack {
            HStack(spacing: ChartDesign.Space.sm) {
                Button { dismiss() } label: { Image(systemName: "xmark") }
                    .accessibilityLabel(tr("닫기")).accessibilityIdentifier("chart.close")
                VStack(alignment: .leading, spacing: 0) {
                    Text(item.title).font(.subheadline.bold()).lineLimit(1)
                    Text(String(format: tr("%@ · 밝기 %@"), space.title, lockBrightness ? tr("100% 고정") : tr("수동"))).font(.caption2).opacity(0.8)
                }
                Spacer()
                Button { touchLocked = true; hideNow() } label: { Image(systemName: "lock.open") }
                    .accessibilityLabel(tr("터치 잠금")).accessibilityIdentifier("chart.touch.lock")
                Button { hideTask?.cancel(); shareOpen = true } label: { Image(systemName: "square.and.arrow.up") }
                    .accessibilityLabel(tr("보내기")).accessibilityIdentifier("chart.send")
                Button { hideTask?.cancel(); settingsOpen = true } label: { Image(systemName: "slider.horizontal.3") }
                if isPatches {
                    Button { aspectRaw = (aspect == .physical ? AspectMode.fill : .physical).rawValue } label: {
                        Image(systemName: aspect == .physical ? "rectangle.arrowtriangle.2.outward" : "rectangle.arrowtriangle.2.inward")
                    }
                    Button { showLabels.toggle() } label: { Image(systemName: showLabels ? "tag.fill" : "tag") }
                    if isTuned {
                        Button { working = originalChart } label: { Image(systemName: "arrow.uturn.backward") }
                        Button { saveName = ""; saving = true } label: { Image(systemName: "square.and.arrow.down.fill") }
                    }
                    Button { sequence.toggle(); seqIndex = 0; seqPaused = false } label: {
                        Image(systemName: sequence ? "square.grid.2x2" : "play.rectangle")
                    }
                }
            }
            .font(.title3)
            .padding(.horizontal, ChartDesign.Space.md).padding(.vertical, ChartDesign.Space.xs)
            .background(.ultraThinMaterial, in: Capsule())
            .padding(.horizontal, ChartDesign.Space.sm)

            if !sequence {
                HStack(spacing: ChartDesign.Space.xs) {
                    Button {
                        let all = OutputSpace.allCases
                        if let i = all.firstIndex(of: space) { space = all[(i + 1) % all.count] }
                        scheduleHide()
                    } label: {
                        Text(space.title)
                            .font(.caption.monospaced().weight(.medium))
                            .padding(.horizontal, ChartDesign.Space.sm)
                            .padding(.vertical, 5)
                            .background(.ultraThinMaterial, in: Capsule())
                    }
                    if isPatches || item.kind == .slate {
                        Button {
                            aspectRaw = (aspect == .physical ? AspectMode.fill : .physical).rawValue
                            scheduleHide()
                        } label: {
                            Text(aspect.title)
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, ChartDesign.Space.sm)
                                .padding(.vertical, 5)
                                .background(.ultraThinMaterial, in: Capsule())
                        }
                    }
                    if isPatches {
                        Button {
                            showLabels.toggle()
                            scheduleHide()
                        } label: {
                            Text(showLabels ? tr("라벨 ON") : tr("라벨 OFF"))
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, ChartDesign.Space.sm)
                                .padding(.vertical, 5)
                                .background(.ultraThinMaterial, in: Capsule())
                        }
                    }
                }
                .padding(.top, ChartDesign.Space.xxs)
            }
            Spacer()
            if sequence, let chart = working {
                HStack(spacing: ChartDesign.Space.md) {
                    Button { seqIndex = (seqIndex - 1 + chart.patches.count) % chart.patches.count } label: { Image(systemName: "backward.fill") }
                    Button { seqPaused.toggle() } label: { Image(systemName: seqPaused ? "play.fill" : "pause.fill") }
                    Button { seqIndex = (seqIndex + 1) % chart.patches.count } label: { Image(systemName: "forward.fill") }
                    Picker(tr("간격"), selection: $interval) {
                        ForEach([1.0, 2.0, 3.0, 5.0], id: \.self) { Text(String(format: tr("%lld초"), Int($0))).tag($0) }
                    }.pickerStyle(.segmented).frame(width: 180)
                    Button { selected = chart.patches[seqIndex] } label: { Image(systemName: "info.circle") }
                }
                .font(.title3)
                .padding(ChartDesign.Space.sm)
                .background(.ultraThinMaterial, in: Capsule())
                .padding(.bottom, ChartDesign.Space.xs)
            } else if savedNotice {
                Label(tr("커스텀 체커에 저장됨"), systemImage: "checkmark.circle.fill")
                    .font(.caption.bold()).padding(ChartDesign.Space.xs).background(.ultraThinMaterial, in: Capsule()).padding(.bottom, ChartDesign.Space.xs)
            } else if item.kind != .slate {
                Text(isTuned ? tr("튜닝 중 · ↩︎ 복원 · ⤓ 저장") : tr("패치 탭: 정보·튜닝 · 화면 탭: 숨김"))
                    .font(.caption).padding(.horizontal, ChartDesign.Space.sm).padding(.vertical, ChartDesign.Space.xs)
                    .background(.ultraThinMaterial, in: Capsule()).padding(.bottom, ChartDesign.Space.xs)
            }
        }
        .foregroundStyle(.primary)
        .simultaneousGesture(TapGesture().onEnded { if !settingsOpen { scheduleHide() } })
        .transition(.opacity)
    }

    /// Colour space / ratio / surround, in a sheet so the controls never vanish while choosing.
    private var displaySettings: some View {
        NavigationStack {
            Form {
                Picker(tr("색공간"), selection: $space) { ForEach(OutputSpace.allCases) { Text($0.title).tag($0) } }
                    .pickerStyle(.segmented)
                // The slate's checker uses the ratio too; only the surround is fixed (black).
                if isPatches || item.kind == .slate {
                    Picker(tr("비율"), selection: $aspectRaw) { ForEach(AspectMode.allCases) { Text($0.title).tag($0.rawValue) } }
                        .pickerStyle(.segmented)
                }
                if isPatches {
                    Picker(tr("주변색"), selection: $surroundRaw) { ForEach(Surround.allCases) { Text($0.title).tag($0.rawValue) } }
                        .pickerStyle(.segmented)
                }
            }
            .navigationTitle(tr("표시 설정"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(tr("완료")) { settingsOpen = false } }
        }
        .presentationDetents([.height(isPatches ? 300 : item.kind == .slate ? 240 : 180)])
    }

    private var warningBadge: some View {
        VStack {
            Label(lock.warnings.joined(separator: " · "), systemImage: "exclamationmark.triangle.fill")
                .font(.caption2.bold())
                .padding(6)
                .background(Color.orange.opacity(0.9), in: Capsule())
                .foregroundStyle(.black)
                .padding(.top, 64)
            Spacer()
        }
        .allowsHitTesting(false)
    }
}

/// One patch at a time, full screen, with corner fiducials and an index so captures can be sorted.
struct SequenceView: View {
    let chart: PatchChart
    let space: OutputSpace
    @Binding var index: Int
    let paused: Bool
    let interval: Double

    var body: some View {
        let patch = chart.patches[min(index, chart.patches.count - 1)]
        ZStack {
            patch.spec.color(in: space)
            GeometryReader { geo in
                let m = min(geo.size.width, geo.size.height) * 0.06
                ForEach(0..<4, id: \.self) { i in
                    Fiducial().frame(width: m, height: m)
                        .position(x: i % 2 == 0 ? m : geo.size.width - m, y: i < 2 ? m : geo.size.height - m)
                }
                Text(String(format: "%03d", index + 1))
                    .font(.system(size: m * 0.5, weight: .bold, design: .monospaced))
                    .padding(4).background(Color.black).foregroundStyle(.white)
                    .position(x: geo.size.width / 2, y: m)
            }
        }
        .accessibilityIgnoresInvertColors()
        .task(id: "\(index)-\(paused)-\(interval)") {
            guard !paused else { return }
            try? await Task.sleep(for: .seconds(interval))
            if !Task.isCancelled { index = (index + 1) % chart.patches.count }
        }
    }
}

/// Black square with white ring and black centre — easy to find in a capture.
struct Fiducial: View {
    var body: some View {
        ZStack {
            Rectangle().fill(Color.black)
            Rectangle().fill(Color.white).padding(4)
            Rectangle().fill(Color.black).padding(8)
            Circle().fill(Color.white).padding(14)
        }
    }
}


/// Transparent hold surface. The initial hint disappears to keep captures unobstructed.
struct TouchUnlockControl: View {
    let unlock: () -> Void
    @State private var showHint = true
    var body: some View {
        Rectangle()
            .fill(.clear)
            .contentShape(Rectangle())
            .ignoresSafeArea()
            .onLongPressGesture(minimumDuration: 1, perform: unlock)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tr("터치 잠금 해제"))
            .accessibilityHint(tr("길게 눌러 잠금 해제"))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { unlock() }
            .accessibilityIdentifier("chart.touch.unlock")
            .overlay(alignment: .top) {
                if showHint {
                    Text(tr("길게 눌러 잠금 해제"))
                        .font(.caption2)
                        .padding(6)
                        .background(.ultraThinMaterial, in: Capsule())
                        .padding()
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .task {
                try? await Task.sleep(for: .seconds(2.5))
                if !Task.isCancelled { showHint = false }
            }
    }
}
