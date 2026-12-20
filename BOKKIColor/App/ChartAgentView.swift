#if canImport(BOKKIBYOA)
import BOKKIBYOA
import SwiftUI

struct ChartOffer: Codable {
    let recipe: LookRecipe
    let proposal: AgentProposal

    init(_ recipe: LookRecipe) {
        self.recipe = recipe
        proposal = AgentProposal(conversation: UUID(), command: UUID(), target: UUID(),
                                 options: UUID(), revision: 1, tool: "create_qr")
    }

    func isCurrent(_ candidate: AgentProposal, active: Bool, latest: ChartOffer?, current: LookRecipe) -> Bool {
        active && latest?.proposal == proposal && latest?.recipe == recipe &&
            permits(candidate, current: current, approved: true)
    }

    func permits(_ candidate: AgentProposal, current: LookRecipe, approved: Bool) -> Bool {
        approved && current == recipe && proposal == candidate && LookHandoff(current) != nil
    }
}

// Only a verified product login may supply these values. No URL or pasteboard input.
struct ChartLogin: Sendable {
    let connection: AgentConnection
    let account: UUID
    let issueTicket: @Sendable () async throws -> String

    func session() async throws -> BYOAHub {
        if let saved = try await Task.detached(operation: {
            try HubKeychain.load(connection, account: account)
        }).value { return saved }
        let hub = try await BYOAHub.connect(to: connection, ticket: issueTicket())
        try await Task.detached { try HubKeychain.save(hub, account: account) }.value
        return hub
    }
}

struct ChartAgentView: View {
    let login: ChartLogin?
    @State private var deviceLogin: ChartLogin?
    @State private var connecting = false
    @State private var connectionError = false
    @State private var connectionRequest = UUID()
    private var currentLogin: ChartLogin? { login ?? deviceLogin }
    @Environment(\.scenePhase) private var phase
    @AppStorage("look.camera") private var camera = Osmo.pocket
    @AppStorage("look.log") private var log = true
    @AppStorage("look.amount") private var level = 8
    @AppStorage("look.city") private var city = "shotguide-golden_years_film"
    @AppStorage("chart.agent.allowRequests") private var allowRequests = false
    @State private var hub: BYOAHub?
    @State private var offer: ChartOffer?
    @State private var pending: AgentStatus?
    @State private var image: CGImage?
    @State private var busy = false
    @State private var failed = false
    @State private var sample: ChartOffer?
    @State private var sampleRejected = false
    @State private var confirmingDisconnect = false
    @State private var disconnected = false
    @State private var receipt: UUID?
    @State private var sampleCity = "shotguide-summer_platform"
    @State private var sampleLevel = 8
    private var synthetic: LookRecipe {
        LookRecipe(camera: .pocket, log: false, city: sampleCity, level: sampleLevel)
    }
    private var current: LookRecipe { LookRecipe(camera: camera, log: log, city: city, level: level) }

    var body: some View {
        Form {
            BYOAAppSettings(product: "chart", hub: hub) {
                Toggle("AI의 QR 생성 요청 허용", isOn: $allowRequests)
                    .accessibilityIdentifier("chart.agent.requests")
                Text("현재 차트의 기종·모드·룩·강도를 사용합니다. 요청마다 미리보기를 확인하고 승인해야 QR이 표시됩니다.")
                    .font(.footnote).foregroundStyle(.secondary)
                Text("연결 수는 등록된 권한 수입니다. 온라인 상태나 작업 승인을 뜻하지 않습니다.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if currentLogin == nil {
                if ChartDeviceAccount.host() != nil {
                    Section("이 기기 연결") {
                        Button("Chart 기기 연결 승인") { Task { await connectDevice() } }
                            .disabled(connecting)
                        if connectionError { Text("기기 인증을 완료하지 못했습니다. 연결 상태를 확인하세요.") }
                    }
                }
                Section {
                    Label(tr("이 기기에서만 테스트"), systemImage: "iphone")
                        .accessibilityIdentifier("chart.agent.local")
                    Text(tr("Chart 계정 인증을 준비 중입니다. 외부 요청은 받지 않습니다."))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if let shot = LookHandoff(synthetic, adaptive: true) {
                    Section("Normal · SDR · QR v2") {
                        Picker(tr("룩"), selection: $sampleCity) {
                            ForEach(ChartAdaptiveLook.names.keys.sorted(), id: \.self) { key in
                                Text(ChartAdaptiveLook.names[key] ?? key).tag(key)
                            }
                        }.accessibilityIdentifier("chart.agent.city")
                        Stepper("\(shot.look.name) · \(sampleLevel)/10", value: $sampleLevel, in: 1...10)
                            .accessibilityIdentifier("chart.agent.level")
                        LookPatches(values: shot.look.levels[sampleLevel]).aspectRatio(1.5, contentMode: .fit)
                        Text(tr("기본 24색 예시입니다. Filter는 본편의 밝기에 맞춰 적응형 룩을 적용합니다."))
                            .font(.caption).foregroundStyle(.secondary)
                        if let sample, sample.recipe == synthetic {
                            Button(tr("승인하고 QR 표시")) {
                                guard sample.permits(sample.proposal, current: synthetic, approved: true),
                                      phase == .active else { return }
                                image = shot.qrImage()
                                failed = image == nil
                                self.sample = nil
                            }.accessibilityIdentifier("chart.agent.approve")
                            Button(tr("거절"), role: .destructive) {
                                self.sample = nil
                                sampleRejected = true
                            }.accessibilityIdentifier("chart.agent.reject")
                        } else {
                            if sampleRejected { Text(tr("요청을 거절했습니다.")) }
                            Button(tr("샘플 요청 미리보기")) {
                                image = nil
                                failed = false
                                sampleRejected = false
                                sample = ChartOffer(synthetic)
                            }.accessibilityIdentifier("chart.agent.preview")
                        }
                    }
                }
            } else {
                if let hub {
                    Button(tr("연결 해제"),role:.destructive) { confirmingDisconnect = true }
                }
                if let shot = LookHandoff(current) {
                    Section("BOKKI LOOK · QR v1") {
                        Text("\(shot.camera.name) · \(shot.log ? "D-Log M" : "Normal")")
                        Text("\(shot.look.name) · \(shot.level)/10")
                        LookPatches(values: shot.look.levels[shot.level]).aspectRatio(1.5,contentMode:.fit)
                    if allowRequests, let pending, let hub {
                        Button(tr("승인하고 QR 표시")) { Task { await decide(hub, pending, true) } }
                        Button(tr("거절"), role: .destructive) { Task { await decide(hub, pending, false) } }
                    }
                }
                }
                if allowRequests && !disconnected { Button(tr("요청 확인")) { Task { await refresh() } } }
                if let receipt { Text(receipt.uuidString).font(.caption.monospaced()).textSelection(.enabled) }
            }
            if let image {
                Section {
                    Image(decorative: image, scale: 1).interpolation(.none).resizable()
                        .scaledToFit().padding(24).background(.white)
                        .accessibilityElement().accessibilityLabel("BOKKI LOOK QR")
                        .accessibilityIdentifier("chart.agent.qr")
                }
            }
            if failed { Text(tr("연결 상태와 현재 룩을 확인하고 다시 시도하세요.")) }
            if busy { ProgressView() }
        }
        .disabled(busy)
        .accessibilityIdentifier("chart.agent.list")
        .navigationTitle("AI Agents")
        .onChange(of: synthetic) { _, _ in
            sample = nil
            sampleRejected = false
            image = nil
        }
        .confirmationDialog(tr("연결 해제"),isPresented:$confirmingDisconnect) {
            Button(tr("연결 해제"),role:.destructive) { Task { await disconnect() } }
        }
        .task(id: phase) {
            if phase == .active {
                await restoreDeviceSession()
                await refresh()
            }
        }
        .onDisappear { connectionRequest = UUID() }
        .onChange(of: allowRequests) { _, _ in
            pending = nil
            offer = nil
            receipt = nil
            image = nil
            Task { await refresh() }
        }
        .onChange(of: current) { _, _ in
            image = nil
            pending = nil
            offer = nil
            Task { await refresh() }
        }
    }

    @MainActor private func refresh() async {
        guard !disconnected, let login = currentLogin, !busy, phase == .active else { return }
        busy = true
        failed = false
        defer { busy = false }
        do {
            let client = try await login.session()
            hub = client
            receipt = nil
            let key = "chart.offer." + login.account.uuidString
            guard allowRequests, LookHandoff(current) != nil else {
                pending = nil
                offer = nil
                UserDefaults.standard.removeObject(forKey: key)
                try await client.publish([])
                return
            }
            let saved = UserDefaults.standard.data(forKey:key).flatMap { try? JSONDecoder().decode(ChartOffer.self,from:$0) }
            let item = saved.flatMap { $0.recipe == current ? $0 : nil } ?? ChartOffer(current)
            UserDefaults.standard.set(try JSONEncoder().encode(item),forKey:key)
            offer = item
            try await client.publish([item.proposal])
            let jobs = try await client.inbox()
            guard allowRequests, !Task.isCancelled, item.recipe == current, offer?.proposal == item.proposal else { return }
            pending = nil
            if let job = jobs.first(where: { $0.proposal == item.proposal }) {
                switch job.phase {
                case .accepted: pending = try await client.report(job,.previewReady)
                case .pending: pending = job
                case .running:
                    if let receipt = UserDefaults.standard.string(forKey:job.proposal.command.uuidString).flatMap(UUID.init(uuidString:)) {
                        _ = try await client.report(job,.complete(receipt))
                    }
                case .completed: receipt = job.result
                default: break
                }
            }
        } catch { await handle(error) }
    }

    @MainActor private func disconnect() async {
        guard let login = currentLogin, let hub, !busy else { return }
        busy = true
        defer { busy = false }
        do {
            try await hub.revoke()
            try await Task.detached { try HubKeychain.forget(login.connection, account: login.account) }.value
            disconnected = true
            deviceLogin = nil
            self.hub = nil
            image = nil
            receipt = nil
            pending = nil
            failed = false
        } catch { await handle(error) }
    }

    @MainActor private func handle(_ error: Error) async {
        failed = true
        pending = nil
        if let login = currentLogin, let reason = error as? BYOAHub.Failure,
           reason == .server(401) || reason == .expired {
            hub = nil
            offer = nil
            image = nil
            receipt = nil
            try? await Task.detached { try HubKeychain.forget(login.connection, account: login.account) }.value
            if deviceLogin != nil { deviceLogin = nil }
        }
    }

    @MainActor private func restoreDeviceSession() async {
        guard login == nil, deviceLogin == nil, !disconnected,
              let host = ChartDeviceAccount.host(),
              let device = try? ChartDeviceAccount.load(for: host) else { return }
        let account = ChartLogin(connection: host, account: device.id) {
            throw BYOAHub.Failure.blocked
        }
        do {
            guard let saved = try await Task.detached(operation: {
                try HubKeychain.load(host, account: device.id)
            }).value else { return }
            guard phase == .active else { return }
            deviceLogin = account
            hub = saved
        } catch {
            connectionError = true
        }
    }

    @MainActor private func connectDevice() async {
        guard !connecting, phase == .active, let host = ChartDeviceAccount.host() else { return }
        connecting = true
        connectionError = false
        let request = UUID()
        connectionRequest = request
        defer {
            connecting = false
            if connectionRequest == request { connectionRequest = UUID() }
        }
        do {
            let device = try await ChartDeviceAccount.create(for: host)
            guard connectionRequest == request, phase == .active else { return }
            let account = ChartLogin(connection: host, account: device.id) {
                try await BYOAHub.deviceTicket(to: host, product: "chart", keyID: device.keyID) {
                    await MainActor.run { connectionRequest == request && phase == .active }
                }
            }
            let connected = try await account.session()
            guard connectionRequest == request, phase == .active else { return }
            deviceLogin = account
            hub = connected
            await refresh()
        } catch {
            if connectionRequest == request { connectionError = true }
        }
    }

    @MainActor private func decide(_ client: BYOAHub, _ job: AgentStatus, _ approve: Bool) async {
        guard allowRequests, !busy, let offer, pending == job, phase == .active else { return }
        busy = true
        pending = nil
        defer { busy = false }
        do {
            if !approve { _ = try await client.report(job,.reject); return }
            let running = try await client.begin(job, confirm: {
                offer.permits($0, current: current, approved: approve)
            }, isCurrent: {
                offer.isCurrent($0, active: allowRequests && phase == .active, latest: self.offer, current: current)
            })
            guard running.phase == .running, phase == .active,
                  offer.isCurrent(running.proposal, active: allowRequests && phase == .active, latest: self.offer, current: current),
                  let qr = LookHandoff(current)?.qrImage() else {
                _ = try await client.report(running,.fail)
                return
            }
            let receipt = UUID()
            UserDefaults.standard.set(receipt.uuidString,forKey:running.proposal.command.uuidString)
            image = qr
            self.receipt = try await client.report(running,.complete(receipt)).result
        } catch { await handle(error) }
    }
}
#endif
