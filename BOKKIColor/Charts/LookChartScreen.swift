import SwiftUI

struct LookPatches: View {
    let values: [Int]
    var body: some View {
        Canvas { context, size in
            let w = size.width / 6, h = size.height / 4
            for (index, code) in values.enumerated() {
                let color = Color(.displayP3, red: Double(code >> 16) / 255,
                                  green: Double((code >> 8) & 255) / 255, blue: Double(code & 255) / 255)
                let cell = CGRect(x: CGFloat(index % 6) * w, y: CGFloat(index / 6) * h, width: w, height: h)
                context.fill(Path(cell.insetBy(dx: w * 0.035, dy: h * 0.035)), with: .color(color))
            }
        }
        .accessibilityHidden(true)
    }
}

struct LookChartBanner: View {
    var body: some View {
        HStack(spacing: 14) {
            if let first = CityLook.vintage.first {
                LookPatches(values: first.levels[8]).frame(width: 80, height: 54)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text("BOKKI LOOK").font(.caption.monospaced().bold()).tracking(1.6)
                Text(tr("룩 차트 촬영")).font(.headline)
                Text("Osmo Pocket 3 · Action 6").font(.caption).foregroundStyle(.white.opacity(0.75))
            }
            Spacer(minLength: 0)
            Image(systemName: "arrow.up.right")
        }
        .foregroundStyle(.white).padding(16).background(.black, in: RoundedRectangle(cornerRadius: 16))
    }
}

// A preview condition belongs to the comparison only. Never encode it in a recipe or QR.
enum SensorPreview: String, CaseIterable {
    case standard = ""
    case night = "3200-5500"
    case warm = "200-2800"
    case cool = "200-9000"

    private static let patches: [String: [[Int]]] = {
        guard let url = Bundle.main.url(forResource: "LookSensors", withExtension: "json"),
              Bundle.main.url(forResource: "LookSensorPreview", withExtension: "plist") != nil,
              let data = try? Data(contentsOf: url),
              let rows = try? JSONDecoder().decode([String: [[Int]]].self, from: data)
        else { return [:] }
        return rows.filter { _, levels in
            levels.count == 11 && levels.allSatisfy { $0.count == 24 && $0.allSatisfy { (0...0xffffff).contains($0) } }
        }
    }()

    var label: String {
        switch self {
        case .standard: tr("기본 룩")
        case .night: "ISO 3200 · 5500 K"
        case .warm: "ISO 200 · 2800 K"
        case .cool: "ISO 200 · 9000 K"
        }
    }

    func sample(_ look: CityLook) -> (key: String, levels: [[Int]])? {
        if self == .standard { return (look.id, look.levels) }
        let key = look.id + "@" + rawValue
        guard let levels = Self.patches[key], levels.first == look.levels.first else { return nil }
        return (key, levels)
    }
}

struct LookChartScreen: View {
    @State private var adaptive = false
    @State private var condition = SensorPreview.standard
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSize
    @ScaledMetric(relativeTo: .caption) private var cellWidth: CGFloat = 90
    @AppStorage("look.camera") private var camera = Osmo.pocket
    @AppStorage("look.log") private var log = true
    @AppStorage("look.amount") private var amount = 8
    @AppStorage("look.city") private var city = "shotguide-golden_years_film"
    @AppStorage("look.saved.v1") private var savedData = Data()
    @State private var group = ""
    @State private var slate: LookSlate?
    @State private var guide: LookHandoff?
    @State private var filmed: LookHandoff?
    @State private var repeatShot: LookHandoff?
    @State private var failedShot: LookHandoff?
    @State private var saveFailed = false
    private var inlineActions: Bool { typeSize.isAccessibilitySize || verticalSize == .compact }
    private var look: CityLook? { CityLook.resolve(city) }
    private var level: Int { min(10, max(0, amount)) }
    private var profile: String { log ? "D-Log M" : "Normal" }
    private var saved: [LookRecipe] { LookRecipe.saved(in: savedData) }
    private func recipe(for look: CityLook) -> LookRecipe {
        LookRecipe(camera: camera, log: log, city: look.id, level: level)
    }
    private var groups: [String] {
        CityLook.library.reduce(into: [""]) { if !$0.contains($1.group) { $0.append($1.group) } }
    }

    var body: some View {
        NavigationStack {
            Group {
                if let look {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 20) {
                            Picker(tr("카메라"), selection: $camera) {
                                ForEach(Osmo.allCases, id: \.self) { Text($0.name).tag($0) }
                            }.pickerStyle(.segmented)
                            ViewThatFits(in: .horizontal) {
                                HStack {
                                    Text(tr("촬영 프로필")).font(.subheadline.bold()).fixedSize()
                                    Spacer()
                                    profilePicker.frame(width: 185)
                                }
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(tr("촬영 프로필")).font(.subheadline.bold())
                                    profilePicker
                                }
                            }
                            Label {
                                Text(tr("카메라와 같은 기종·프로필을 고르세요. 첫 2초에 QR 전체를 담고 끊지 말고 촬영하세요."))
                                    .fixedSize(horizontal: false, vertical: true)
                            } icon: {
                                Image(systemName: "video")
                            }
                            .font(.footnote).foregroundStyle(.secondary)
                            comparison(look)
                            if inlineActions { actions(look) }
                            if !saved.isEmpty { savedLooks }
                            library
                            Text(tr("카메라 원본은 그대로 유지됩니다. 일부 룩을 저장하려면 Filter PRO가 필요합니다."))
                                .font(.footnote).foregroundStyle(.secondary)
                        }.padding(18).frame(maxWidth: 680).frame(maxWidth: .infinity)
                    }
                    .safeAreaInset(edge: .bottom) {
                        if !inlineActions {
                            actions(look).frame(maxWidth: 640).padding(.horizontal, 16).padding(.bottom, 10)
                                .background(.regularMaterial)
                        }
                    }
                } else if !CityLook.library.isEmpty {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            Text(tr("이전에 선택한 룩이 없습니다. 촬영할 룩을 다시 선택하세요."))
                                .font(.callout)
                            if !saved.isEmpty { savedLooks }
                            library
                        }.padding(18).frame(maxWidth: 680)
                    }
                } else { ContentUnavailableView(tr("룩을 불러올 수 없습니다"), systemImage: "square.grid.3x2") }
            }
            .navigationTitle("BOKKI LOOK").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("닫기")) { dismiss() } } }
        }
        .onAppear {
            if let look {
                city = look.id
                if !CityLook.vintage.contains(where: { $0.id == city }) { group = look.group }
            }
        }
        .alert(tr("QR을 만들 수 없습니다"), isPresented: Binding(
            get: { failedShot != nil }, set: { if !$0 { failedShot = nil } }
        ), presenting: failedShot) { shot in
            Button(tr("다시 시도")) { Task { @MainActor in show(shot) } }
            Button(tr("취소"), role: .cancel) {}
        } message: { _ in Text(tr("같은 촬영 설정으로 다시 시도하세요.")) }
        .alert(tr("저장한 설정을 변경할 수 없습니다"), isPresented: $saveFailed) {
            Button(tr("닫기")) {}
        } message: { Text(tr("기존 저장 목록은 그대로 두었습니다. 현재 설정으로 QR 촬영은 가능합니다.")) }
        .fullScreenCover(item: $slate, onDismiss: {
            guide = filmed
            filmed = nil
        }) { $0 }
        .sheet(item: $guide, onDismiss: {
            if let shot = repeatShot {
                repeatShot = nil
                show(shot)
            }
        }) { shot in
            FilterGuide(camera: shot.camera, log: shot.log, look: shot.look, level: shot.level, adaptive: shot.adaptive) {
                repeatShot = shot
                guide = nil
            }
        }
        #if DEBUG
        .task {
            if UserDefaults.standard.string(forKey: "previewPage") == "guide", let look { guide = LookHandoff(recipe(for: look), adaptive: adaptive && condition == .standard) }
            if UserDefaults.standard.string(forKey: "previewPage") == "qr", let look,
               let shot = LookHandoff(recipe(for: look), adaptive: adaptive && condition == .standard) { show(shot) }
        }
        #endif
    }

    private var profilePicker: some View {
        Picker(tr("촬영 프로필"), selection: $log) {
            Text("D-Log M").tag(true)
            Text("Normal").tag(false)
        }.labelsHidden().pickerStyle(.segmented)
    }

    private func actions(_ look: CityLook) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: 8))
        return VStack(spacing: 4) {
            layout {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(look.name)  \(level)/10").font(.subheadline.bold().monospacedDigit())
                    Text("\(camera.name) · \(profile)").font(.caption).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading)
                Button { guide = LookHandoff(recipe(for: look), adaptive: adaptive && condition == .standard) } label: {
                    Label(tr("연동 안내"), systemImage: "info.circle").font(.footnote)
                        .frame(minHeight: 44)
                }.fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: true)
                    .accessibilityIdentifier("look.guide")
            }
            Button {
                if let shot = LookHandoff(recipe(for: look), adaptive: adaptive && condition == .standard) { show(shot) }
            } label: {
                Label(tr("촬영용 QR 차트 열기"), systemImage: "qrcode.viewfinder")
                    .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 7)
            }.buttonStyle(.borderedProminent).tint(.primary)
                .foregroundStyle(Color(uiColor: .systemBackground))
                .accessibilityIdentifier("look.show")
        }
    }

    private func toggle(_ recipe: LookRecipe) {
        let changed = recipe.toggled(in: savedData)
        guard changed != savedData else { saveFailed = true; return }
        savedData = changed
    }

    private func comparison(_ look: CityLook) -> some View {
        let current = recipe(for: look)
        let bookmarked = saved.contains(current)
        let choices = SensorPreview.allCases.filter { $0.sample(look) != nil }
        let selected = choices.contains(condition) ? condition : .standard
        let sample = selected.sample(look) ?? (key: look.id, levels: look.levels)
        return VStack(spacing: 10) {
            HStack {
                Text(look.name).font(.title2.bold())
                Spacer()
                Text("\(level) / 10").font(.headline.monospacedDigit())
                Button { toggle(current) } label: {
                    Image(systemName: bookmarked ? "bookmark.fill" : "bookmark")
                        .frame(width: 44, height: 44)
                }.buttonStyle(.plain)
                    .accessibilityLabel(bookmarked ? tr("저장한 설정 삭제") : tr("현재 촬영 설정 저장"))
            }
            if choices.count > 1 {
                Menu {
                    Picker(tr("CAM 촬영 조건"), selection: $condition) {
                        ForEach(choices, id: \.self) { option in Text(option.label).tag(option) }
                    }
                } label: {
                    HStack {
                        Label(tr("CAM 촬영 조건"), systemImage: "camera.aperture")
                        Spacer()
                        Text(selected.label).monospacedDigit()
                        Image(systemName: "chevron.up.chevron.down")
                    }.font(.subheadline).frame(minHeight: 44).contentShape(Rectangle())
                }
                if selected != .standard {
                    Text(tr("CAM 센서 보정 예시입니다. 촬영 조건은 QR과 책갈피에 저장되지 않습니다."))
                        .font(.footnote).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            LookPhotoPreview(city: sample.key, level: level, log: log, adaptive: $adaptive) {
                HStack(spacing: 14) {
                    ForEach([false, true], id: \.self) { graded in
                        VStack(alignment: .leading) {
                            Text(graded ? "LOOK" : "ORIGINAL").font(.caption2.monospaced()).tracking(1)
                            LookPatches(values: sample.levels[graded ? level : 0]).aspectRatio(1.5, contentMode: .fit)
                        }
                    }
                }
            }
            Slider(value: Binding(get: { Double(level) }, set: { amount = Int($0.rounded()) }),
                   in: 0...10, step: 1) { Text(tr("룩 강도")) }.tint(.white)
                .accessibilityValue("\(level)/10")
            if level == 0 {
                Text(log ? tr("룩은 꺼지고 D-Log M 변환만 적용됩니다.") : tr("룩과 로그 변환이 모두 꺼져 있습니다."))
                    .font(.footnote).frame(maxWidth: .infinity, alignment: .leading)
            }
        }.foregroundStyle(.white).padding(16).background(.black, in: RoundedRectangle(cornerRadius: 16))
            .onChange(of: look.id) { _, _ in
                if condition.sample(look) == nil { condition = .standard }
            }
    }

    private var savedLooks: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(tr("저장한 촬영 설정"), systemImage: "bookmark.fill").font(.subheadline.bold())
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    ForEach(saved) { item in
                        if let choice = item.look {
                            Button {
                                adaptive = false
                                camera = item.camera
                                log = item.log
                                city = choice.id
                                amount = item.level
                                group = choice.group
                            } label: {
                                HStack {
                                    LookPatches(values: choice.levels[item.level]).frame(width: 45, height: 30)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("\(choice.name)  \(item.level)/10").font(.subheadline.bold())
                                        Text(item.camera.name + " · " + (item.log ? "D-Log M" : "Normal"))
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                }.padding(10).background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                                .overlay {
                                    if recipe(for: choice) == item && city == item.city {
                                        RoundedRectangle(cornerRadius: 12).strokeBorder(.blue, lineWidth: 2)
                                    }
                                }
                            }.buttonStyle(.plain)
                            .contextMenu {
                                Button(role: .destructive) { toggle(item) } label: {
                                    Label(tr("저장한 설정 삭제"), systemImage: "trash")
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var library: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(groups, id: \.self) { key in
                        Button(key.isEmpty ? tr("빈티지 추천") : key) { group = key }
                            .font(.subheadline.weight(.medium)).padding(.horizontal, 13).frame(minHeight: 44)
                            .accessibilityAddTraits(key == group ? .isSelected : [])
                            .foregroundStyle(key == group ? Color(uiColor: .systemBackground) : .primary)
                            .background(key == group ? Color.primary : Color(uiColor: .secondarySystemBackground), in: Capsule())
                    }
                }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: min(220, cellWidth)), spacing: 10)], spacing: 14) {
                ForEach(group.isEmpty ? CityLook.vintage : CityLook.library.filter { $0.group == group }) { item in
                    Button { city = item.id } label: {
                        VStack(spacing: 6) {
                            LookPatches(values: item.levels[10]).aspectRatio(1.6, contentMode: .fit)
                                .padding(6).background(.black, in: RoundedRectangle(cornerRadius: 7))
                                .overlay { if item.id == city { RoundedRectangle(cornerRadius: 7).strokeBorder(.blue, lineWidth: 3) } }
                            Text(item.name).font(.caption.bold()).lineLimit(2).multilineTextAlignment(.center)
                        }
                    }.buttonStyle(.plain).accessibilityAddTraits(item.id == city ? .isSelected : [])
                }
            }
        }
    }

    private func show(_ shot: LookHandoff) {
        guard let image = shot.qrImage() else {
            failedShot = shot
            return
        }
        filmed = shot
        slate = LookSlate(qr: image, look: shot.look, level: shot.level,
                          source: shot.camera.name + "  /  " + (shot.log ? "D-Log M" : (shot.adaptive ? "Normal · ADAPTIVE" : "Normal")))
    }
}

private struct FilterGuide: View {
    let camera: Osmo
    let log: Bool
    let look: CityLook
    let level: Int
    let adaptive: Bool
    let repeatQR: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var copied = false
    @State private var unavailable = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        LookPatches(values: look.levels[level]).frame(width: 78, height: 52)
                            .padding(4).background(.black, in: RoundedRectangle(cornerRadius: 6))
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(look.name)   \(level)/10").font(.headline)
                            Text(camera.name + (log ? " · D-Log M" : " · Normal")).font(.caption)
                        }
                    }
                    if adaptive {
                        Label(tr("적응형 QR은 지원 버전의 Filter에서 SDR 영상에 자동 적용됩니다. 구버전에서는 적응형을 끄고 다시 촬영하세요."), systemImage: "qrcode")
                    }
                    Text(tr("첫 2초에 QR 전체를 담고 촬영을 이어 가세요. 원본을 iPhone 또는 iPad로 옮긴 뒤 Filter에서 한 편만 선택하세요."))
                    if level == 0 {
                        Text(log ? tr("룩은 꺼지고 D-Log M 변환만 적용됩니다.") : tr("룩과 로그 변환이 모두 꺼져 있습니다."))
                    } else if !log {
                        Text(tr("Normal은 변환 LUT 없이 선택한 룩만 적용합니다."))
                    }
                } header: { Text(tr("촬영 설정")) }
                Section {
                    DisclosureGroup(tr("Filter가 QR을 읽지 못했나요?")) {
                        Text(tr("편집을 마친 뒤 원본 한 편을 다시 여세요. 이미 처리한 영상에서는 QR을 건너뜁니다."))
                        Button(action: repeatQR) {
                            Label(tr("같은 설정으로 QR 다시 열기"), systemImage: "qrcode.viewfinder")
                        }.accessibilityIdentifier("look.reopen")
                        Text(tr("첫 2초에 QR 하나만 흰 여백까지 담으세요. 초점을 맞추고 화면 반사를 피하세요."))
                        Text(tr("기종이나 프로필이 다르면 이 안내를 닫고 촬영 설정을 바꾸세요."))
                    }
                }
                if log {
                    Section {
                        Text(tr("선택한 기종의 DJI 변환 LUT를 원래 파일명으로 한 번만 가져오세요. 파일명이 바뀌었다면 아래 이름을 사용하세요."))
                        Link(destination: camera.download) {
                            Label(tr("DJI 변환 LUT 다운로드"), systemImage: "arrow.down.circle")
                        }
                        Text(camera.downloadName).font(.footnote.monospaced()).foregroundStyle(.secondary)
                        Button {
                            UIPasteboard.general.string = camera.file
                            copied = true
                        } label: {
                            HStack {
                                Text(camera.file).font(.footnote.monospaced())
                                Spacer()
                                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            }
                        }.accessibilityHint(tr("파일 이름 복사"))
                        Text(tr("Filter의 All 목록 끝에서 Import를 누르세요. 이 기기의 LUT를 등록하기 전에는 미리보기만 가능하며 저장과 공유는 할 수 없습니다."))
                            .foregroundStyle(.secondary)
                    } header: { Text("D-Log M → Rec.709") }
                }
                Section {
                    Text(tr("Filter 열기는 선택기만 요청합니다. 편집 중이면 작업을 마친 뒤 원본을 여세요. QR을 지원하지 않는 버전은 업데이트하세요."))
                    Text(tr("기종·프로필·룩·강도를 확인하세요. Trim에서 QR이 완전히 사라진 장면으로 시작점을 옮긴 뒤 저장하세요. 변경이 없으면 원본이 그대로 전달될 수 있습니다."))
                    Text(tr("Editor와 Encoder에는 저장본을 가져오세요. 처리 기록이 사라지고 QR이 남아 있으면 Filter에서 룩이 다시 적용될 수 있습니다."))
                        .foregroundStyle(.secondary)
                } header: { Text(tr("미리보기와 저장")) }
            }
            .font(.subheadline)
            .navigationTitle("BOKKI Filter").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(tr("닫기")) { dismiss() } }
            .safeAreaInset(edge: .bottom) {
                Button {
                    openURL(LookHandoff.filterURL) { accepted in unavailable = !accepted }
                } label: {
                    Label(tr("BOKKI Filter 열기"), systemImage: "arrow.up.forward.app")
                        .font(.headline).frame(maxWidth: 600).padding(.vertical, 7)
                }.buttonStyle(.borderedProminent).padding().background(.regularMaterial)
                    .accessibilityIdentifier("look.filter")
            }
            .alert(tr("BOKKI Filter를 열 수 없습니다"), isPresented: $unavailable) {
                Button(tr("닫기")) {}
            } message: { Text(tr("QR 연동을 지원하는 BOKKI Filter가 이 기기에 설치되어 있는지 확인하세요.")) }
        }
    }
}

private struct LookSlate: View, Identifiable {
    let id = UUID()
    let qr: CGImage
    let look: CityLook
    let level: Int
    let source: String
    @Environment(\.dismiss) private var dismiss
    @State private var lock = DisplayLock()
    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > geo.size.height
            let side = min(geo.size.width, geo.size.height)
            let layout = wide ? AnyLayout(HStackLayout(spacing: 18)) : AnyLayout(VStackLayout(spacing: 18))
            layout {
                Image(decorative: qr, scale: 1).interpolation(.none).resizable().scaledToFit()
                    .padding(side * 0.073).background(.white)
                    .frame(width: side * 0.84, height: side * 0.84)
                VStack(spacing: 10) {
                    Text("BOKKI LOOK   ·   \(level)/10").font(.caption.monospaced())
                    Text(look.name).font(.largeTitle.bold())
                    LookPatches(values: look.levels[level]).aspectRatio(1.5, contentMode: .fit)
                    Text(source).font(.subheadline.monospaced())
                }.lineLimit(1).minimumScaleFactor(0.5).frame(maxWidth: side * 0.85, maxHeight: side * 0.88)
            }.padding(10).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .foregroundStyle(.white).background(.black).statusBarHidden().persistentSystemOverlays(.hidden)
        .contentShape(Rectangle()).onTapGesture { dismiss() }
        .accessibilityElement().accessibilityLabel(Text("\(source), \(look.name), \(level)/10"))
        .accessibilityHint(tr("닫기")).accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("look.slate")
        .accessibilityAction { dismiss() }
        .onAppear { lock.start(lockBrightness: true) }.onDisappear { lock.stop() }
    }
}
