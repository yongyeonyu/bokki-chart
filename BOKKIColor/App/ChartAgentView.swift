#if canImport(BOKKIBYOA)
import BOKKIBYOA
import CryptoKit
import SwiftUI
import UIKit
import Security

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
    func session() async throws -> BYOAHub {
        guard let saved = try await restored() else { throw BYOAHub.Failure.expired }
        return saved
    }

    func restored() async throws -> BYOAHub? {
        #if CHART_SESSION_DEADLINE
        return try await HubKeychain.loadValidated(connection, account: account)
        #else
        return try await Task.detached { try HubKeychain.load(connection, account: account) }.value
        #endif
    }
}

// The SDK stores a protected packet until the server confirms its original receipt.
@MainActor
final class ChartQRDelivery {
    private static var stores: [URL: ChartDelivery] = [:]
    let directory: URL
    let store: ChartDelivery

    init(_ login: ChartLogin) throws {
        let hostKey = SHA256.hash(data: Data(login.connection.host.utf8)).map { String(format: "%02x", $0) }.joined()
        let folder = URL.applicationSupportDirectory.appending(path: "QRDelivery")
            .appending(path: hostKey).appending(path: login.account.uuidString)
        directory = folder
        if let cached = Self.stores[folder] { store = cached }
        else {
            let created = try ChartDelivery(directory: folder)
            var url = folder
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try url.setResourceValues(values)
            Self.stores[folder] = created
            store = created
        }
    }

    func hasPacket(_ proposal: AgentProposal) -> Bool {
        FileManager.default.fileExists(atPath: directory.appending(path: proposal.command.uuidString + ".json").path)
    }

    func clear() async throws {
        for file in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            where file.pathExtension == "json" {
            if let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent) {
                try await store.discard(id)
            }
        }
    }
}

struct ChartRegistration {
    let request = UUID()
    let started: ContinuousClock.Instant
    private(set) var response: String?

    init(now: ContinuousClock.Instant = .now) { started = now }

    mutating func accept(_ url: URL, now: ContinuousClock.Instant = .now) -> Bool {
        let parts = url.absoluteString.split(separator: "/", omittingEmptySubsequences: false)
        guard response == nil, now >= started, now - started < .seconds(600),
              parts.count == 5, parts[0] == "bokki-byoa-chart:", parts[1].isEmpty,
              parts[2] == "register", parts[3].count == 36, parts[4].count == 36,
              UUID(uuidString: String(parts[3])) == request,
              UUID(uuidString: String(parts[4])) != nil else { return false }
        response = String(parts[4])
        return true
    }
}

// Only the two signed apps can exchange the short-lived registration packet.
// Neither routing URL carries the management credential.
struct ChartHandoffChallenge: Codable, Equatable {
    let r: String
    let s: String
    let product: String
    let expires: Int

    func matches(_ request: UUID, response: String, now: Int) -> Bool {
        product == "chart" && r == request.uuidString.lowercased() &&
            s == response.lowercased() && UUID(uuidString: s) != nil &&
            expires > now && expires <= now + 45
    }
}

private struct ChartManagerHandoff {
    private struct Reply: Encodable {
        let r, s, product, code: String
        let expires: Int
    }
    let group: String
    let request: UUID
    let response: String

    init(request: UUID, response: String) throws {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "ChartHandoffGroup") as? String,
              group.hasSuffix(".com.bokki.byoa.chart.handoff"), !group.contains("$") else {
            throw BYOAHub.Failure.invalidResponse
        }
        self.group = group
        self.request = request
        self.response = response.lowercased()
    }

    private func item(_ kind: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrAccessGroup as String: group,
         kSecAttrService as String: "com.bokki.byoa.chart.handoff.v1",
         kSecAttrAccount as String: kind + "." + response,
         kSecAttrSynchronizable as String: false]
    }

    func challenge() throws -> ChartHandoffChallenge {
        var query = item("challenge")
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { throw BYOAHub.Failure.invalidResponse }
        let challenge = try JSONDecoder().decode(ChartHandoffChallenge.self, from: data)
        guard challenge.matches(request, response: response, now: Int(Date().timeIntervalSince1970))
        else { throw BYOAHub.Failure.invalidResponse }
        return challenge
    }

    func save(_ value: BYOAHub.Pairing, for original: ChartHandoffChallenge) throws {
        let expiry = min(original.expires, value.expires)
        guard try challenge() == original, expiry > Int(Date().timeIntervalSince1970),
              !value.code.isEmpty else { throw BYOAHub.Failure.invalidResponse }
        let packet = Reply(r: original.r, s: response, product: "chart", code: value.code, expires: expiry)
        var attributes = item("reply")
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly
        attributes[kSecValueData as String] = try JSONEncoder().encode(packet)
        guard SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess else {
            throw BYOAHub.Failure.invalidResponse
        }
    }

    func discardReply() {
        SecItemDelete(item("reply") as CFDictionary)
    }
}

struct ChartAgentView: View {
    @State private var registration: ChartRegistration?
    @State private var preparingRegistration = false
    @State private var completingRegistration = false
    let login: ChartLogin?
    var requestEntry = false
    @State private var resolvingSession = true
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
    private let allowRequests = true
    @State private var hub: BYOAHub?
    @State private var offer: ChartOffer?
    @State private var pending: AgentStatus?
    // Enable only with the matching SDK. The pinned rc.7 lacks this API.
    #if CHART_RECONNECT
    @State private var reconnect: BYOAHub.ChartReconnectRequest?
    @State private var grantDuration: AgentGrantDuration = .month
    private var hasReconnect: Bool { reconnect != nil }
    #else
    private var hasReconnect: Bool { false }
    #endif
    @State private var polling = false
    @State private var busy = false
    @State private var visible = true
    @State private var refreshRequested = false
    @State private var requestRevision = UUID()
    private var active: Bool { visible && phase == .active && !disconnected }
    @State private var failed = false
    @State private var confirmingDisconnect = false
    @State private var disconnected = false
    @State private var receipt: UUID?
    private var current: LookRecipe { LookRecipe(camera: camera, log: log, city: city, level: level) }

    private func approvalLabel(_ title: String) -> some View {
        Text(title).font(.headline)
            .foregroundStyle(.black)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(Color(red: 0.08, green: 0.86, blue: 0.77), in: RoundedRectangle(cornerRadius: 14))
    }

    private var agentSettingsSection: some View {
        Section("BOKKI BYOA") {
            Button {
                guard let hub else { return }
                Task { await openManagerForRegistration(hub) }
            } label: {
                approvalLabel(tr("AI Agents 연결"))
            }.buttonStyle(.plain).disabled(hub == nil || connecting || preparingRegistration || completingRegistration)
            Text(tr("인증하면 BOKKI BYOA에 Chart를 등록합니다. 처음 연결할 때는 AI가 보여주는 연결 번호를 BYOA에 입력하고 승인하세요.")).font(.footnote).foregroundStyle(.secondary)
        }
    }

    var body: some View {
        Form {
            if currentLogin == nil && ChartDeviceAccount.host() == nil { Text(tr("연결 상태를 확인하고 다시 시도하세요.")) }
            if resolvingSession || (busy && currentLogin == nil) {
                ProgressView(tr("QR 요청 대기 중"))
            } else if currentLogin == nil {
                if ChartDeviceAccount.host() != nil {
                    Section("이 기기 연결") {
                        Button { Task { await connectDevice() } } label: {
                            approvalLabel(tr("AI Agents 연결"))
                        }.buttonStyle(.plain).disabled(connecting)
                        .accessibilityIdentifier("chart.agent.connect")
                        Text(tr("인증하면 BOKKI BYOA에 Chart를 등록합니다. 처음 연결할 때는 AI가 보여주는 연결 번호를 BYOA에 입력하고 승인하세요."))
                            .font(.footnote).foregroundStyle(.secondary)
                        if connectionError { Text("기기 인증을 완료하지 못했습니다. 연결 상태를 확인하세요.") }
                    }
                }
            } else {
                if !hasReconnect && pending == nil && !disconnected && (receipt == nil || failed || !polling) {
                    if polling && !failed {
                        Label(tr("QR 요청 대기 중"), systemImage: "clock")
                            .foregroundStyle(.secondary)
                    } else {
                        Button { Task { await refresh() } } label: {
                            approvalLabel(tr("요청 확인"))
                        }.buttonStyle(.plain)
                    }
                }
                #if CHART_RECONNECT
                if let item = reconnect, let hub, let preview = offer {
                    Section(tr("QR 생성 요청")) {
                        Picker(tr("권한 기간"), selection: $grantDuration) {
                            Text(tr("하루")).tag(AgentGrantDuration.day)
                            Text(tr("일주일")).tag(AgentGrantDuration.week)
                            Text(tr("한 달")).tag(AgentGrantDuration.month)
                            Text(tr("1년")).tag(AgentGrantDuration.year)
                            Text(tr("제한 없음")).tag(AgentGrantDuration.unlimited)
                        }.pickerStyle(.menu)
                        Text(tr("현재 룩의 QR 이미지 한 장을 보냅니다. 권한이 만료되면 같은 브라우저에서 다시 승인을 요청할 수 있습니다. 연결을 해제하면 접근이 중단됩니다."))
                        if let look = preview.recipe.look {
                            Text([preview.recipe.camera.name, preview.recipe.log ? "D-Log M" : "Normal", look.name, String(preview.recipe.level) + "/10"].joined(separator: " · "))
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        Button { Task { await resolveReconnect(hub, item, preview, true) } } label: {
                            approvalLabel(tr("재연결하고 QR 보내기"))
                        }.buttonStyle(.plain)
                        Button(tr("거절"), role: .destructive) {
                            Task { await resolveReconnect(hub, item, preview, false) }
                        }
                    }
                }
                #endif
                if let pending, let hub {
                    Section(tr("QR 생성 요청")) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(tr("요청한 AI에 QR 이미지 한 장을 보냅니다."))
                            if let look = current.look {
                                Text([current.camera.name, current.log ? "D-Log M" : "Normal", look.name, String(current.level) + "/10"].joined(separator: " · "))
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        Button { Task { await decide(hub, pending, true) } } label: {
                            approvalLabel(tr("QR 보내기"))
                        }.buttonStyle(.plain)
                        Button(tr("거절"), role: .destructive) { Task { await decide(hub, pending, false) } }
                    }
                }
                if !hasReconnect && pending == nil, receipt != nil { Label(tr("PNG 전송 완료"), systemImage: "checkmark.circle.fill") }
            }
            if connectionError && currentLogin != nil {
                Text(tr("BOKKI BYOA에서 Chart 등록 상태를 확인하세요."))
            }
            if failed { Text(tr("연결 상태를 확인하고 다시 시도하세요.")) }
            if busy && !resolvingSession && currentLogin != nil { ProgressView() }
            // A push may arrive before the browser has submitted its request.
            // Keep management available from Settings without flashing it on launch.
            if currentLogin != nil && pending == nil && !resolvingSession && !busy && !hasReconnect &&
                !requestEntry {
                agentSettingsSection
                if hub != nil {
                    Button(tr("연결 해제"), role: .destructive) { confirmingDisconnect = true }
                }
            }
        }
        .disabled(busy)
        .accessibilityIdentifier("chart.agent.list")
        .navigationTitle("AI Agents")
        .confirmationDialog(tr("연결 해제"),isPresented:$confirmingDisconnect) {
            Button(tr("연결 해제"),role:.destructive) { Task { await disconnect() } }
        }
        .task(id: phase) {
            if phase == .active {
                resolvingSession = true
                await completeRegistrationIfReady()
                await restoreDeviceSession()
                await refresh()
                if !Task.isCancelled && phase == .active { resolvingSession = false }
            }
        }
        .task(id: active && currentLogin != nil && allowRequests) {
            guard active, currentLogin != nil, allowRequests else { return }
            // A foreground visit has a finite, cancellable read-only polling window.
            // Every job still requires the visible approval button below.
            polling = true
            defer { polling = false }
            for attempt in 0..<60 {
                guard !Task.isCancelled, active, allowRequests else { return }
                if attempt > 0 {
                    try? await Task.sleep(for: .seconds(5))
                    guard !Task.isCancelled, active, allowRequests else { return }
                }
                await checkPendingRequest()
            }
        }
        .onOpenURL { url in
            guard visible, !disconnected, currentLogin != nil, hub != nil,
                  registration?.accept(url) == true else { return }
            Task { await completeRegistrationIfReady() }
        }
        .onAppear { visible = true }
        .onDisappear {
            registration = nil
            visible = false
            connectionRequest = UUID()
            invalidatePreview()
        }
        .onChange(of: phase) { _, next in
            if next != .active {
                resolvingSession = true
                connectionRequest = UUID()
                invalidatePreview()
            }
        }
        .onChange(of: current) { _, _ in
            invalidatePreview()
                Task { await refresh() }
        }
    }

    @MainActor private func invalidatePreview() {
        requestRevision = UUID()
        pending = nil
        #if CHART_RECONNECT
        reconnect = nil
        #endif
        offer = nil
    }

    @MainActor private func finishBusy() {
        busy = false
        if refreshRequested {
            refreshRequested = false
            if active { Task { await refresh() } }
        }
    }

    @MainActor private func isCurrent(_ revision: UUID) -> Bool {
        active && requestRevision == revision && !Task.isCancelled
    }

    @MainActor private func presentRequest(_ job: AgentStatus) {
        // Clear only the previous success message. Recovery still uses the stored receipt.
        receipt = nil
        #if CHART_RECONNECT
        reconnect = nil
        #endif
        pending = job
    }

    #if CHART_RECONNECT
    @MainActor private func readReconnect(_ client: BYOAHub, _ preview: ChartOffer, _ revision: UUID) async throws {
        guard let item = try await client.chartReconnectRequest(),
              item.expires > Int(Date().timeIntervalSince1970), pending == nil, !hasReconnect,
              preview.isCurrent(preview.proposal, active: isCurrent(revision), latest: offer, current: current)
        else { return }
        receipt = nil
        failed = false
        grantDuration = .month
        reconnect = item
    }

    @MainActor private func resolveReconnect(_ client: BYOAHub, _ item: BYOAHub.ChartReconnectRequest,
                                            _ preview: ChartOffer, _ approve: Bool) async {
        let revision = requestRevision
        guard !busy, pending == nil, reconnect == item, let login = currentLogin,
              preview.isCurrent(preview.proposal, active: isCurrent(revision), latest: offer, current: current)
        else { return }
        busy = true
        reconnect = nil
        do {
            guard item.expires > Int(Date().timeIntervalSince1970) else { throw BYOAHub.Failure.blocked }
            guard approve else {
                try await client.rejectChartReconnect(item)
                finishBusy()
                return
            }
            let job = try await client.approveChartReconnect(item, proposal: preview.proposal, duration: grantDuration)
            guard job.phase == .pending, login.account == currentLogin?.account,
                  preview.isCurrent(job.proposal, active: isCurrent(revision), latest: offer, current: current)
            else { throw BYOAHub.Failure.blocked }
            // Keep the busy lock through the handoff to the normal delivery path.
            await sendApproved(client, job, login, preview, revision)
        } catch {
            if isCurrent(revision) { await handle(error) }
            finishBusy()
        }
    }
    #endif

    @MainActor private func checkPendingRequest() async {
        #if CHART_RECONNECT
        if let item = reconnect {
            guard !busy, item.expires <= Int(Date().timeIntervalSince1970) else { return }
            reconnect = nil
        }
        #endif
        guard active, allowRequests, !busy, pending == nil,
              let login = currentLogin, let offer,
              offer.recipe == current, LookHandoff(current) != nil else { return }
        let revision = requestRevision
        do {
            let client: BYOAHub
            if let hub, hub.session.expires > Int(Date().timeIntervalSince1970) { client = hub }
            else { client = try await login.session() }
            let jobs = try await client.inbox()
            guard active, !busy, allowRequests, self.offer?.proposal == offer.proposal,
                  offer.recipe == current else { return }
            guard let job = jobs.first(where: { $0.proposal == offer.proposal }) else {
                #if CHART_RECONNECT
                try await readReconnect(client, offer, revision)
                #endif
                return
            }
            switch job.phase {
            case .accepted:
                // Only the matching request advances to the approval preview.
                let preview = try await client.report(job, .previewReady)
                if active, self.offer?.proposal == offer.proposal { presentRequest(preview) }
            case .pending:
                presentRequest(job)
            case .running, .completed, .rejected, .cancelled, .failed:
                // Reconcile terminal or expired candidates through the existing
                // recovery path. Never approve or send from the polling loop.
                await refresh()
            }
        } catch BYOAHub.Failure.server(409) {
            await refresh()
        } catch BYOAHub.Failure.server(404) {
            await refresh()
        } catch {
            guard isCurrent(revision), !busy, currentLogin?.account == login.account else { return }
            await handle(error)
        }
    }

    @MainActor private func refresh() async {
        guard active, let login = currentLogin else { return }
        if busy {
            refreshRequested = true
            return
        }
        busy = true
        failed = false
        let revision = requestRevision
        defer { finishBusy() }
        do {
            let client = try await login.session()
            guard isCurrent(revision) else { return }
            hub = client
            pending = nil
            #if CHART_RECONNECT
            reconnect = nil
            #endif
            let delivery = try ChartQRDelivery(login)
            let key = "chart.offer." + login.account.uuidString
            let defaults = UserDefaults.standard
            let saved = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(ChartOffer.self, from: $0) }
            let enabled = allowRequests && LookHandoff(current) != nil
            var item = saved
            var job: AgentStatus?
            if let saved {
                do {
                    job = try await client.recover(saved.proposal)
                } catch BYOAHub.Failure.server(404) {
                    // An offered candidate may not have been requested yet.
                    if delivery.hasPacket(saved.proposal) {
                        try await delivery.store.discard(saved.proposal.command)
                        item = nil
                    }
                }
            }
            guard isCurrent(revision) else { return }

            if let saved, let status = job {
                let sameRecipe = enabled && saved.recipe == current
                let hasPacket = delivery.hasPacket(saved.proposal)
                switch status.phase {
                case .completed:
                    // An inbox does not include terminal jobs. Recover the exact
                    // staged receipt, or a receipt already verified before a restart.
                    if hasPacket {
                        let verified = try await delivery.store.recover(saved.proposal, via: client)
                        try await finishDelivery(verified, delivery: delivery, login: login)
                    } else if let result = status.result,
                              defaults.string(forKey: pngReceiptKey(saved.proposal)) == result.uuidString {
                        _ = try await client.recover(saved.proposal, receipt: result)
                        receipt = result
                    } else {
                        failed = true
                    }
                    item = nil
                case .running:
                    if sameRecipe && hasPacket {
                        guard isCurrent(revision) else { return }
                        try await resumeDelivery(status, delivery: delivery, login: login, client: client)
                        item = nil
                    } else {
                        if hasPacket { try await delivery.store.discard(saved.proposal.command) }
                        _ = try await client.report(status, .cancel)
                        item = nil
                    }
                case .accepted, .pending:
                    if !sameRecipe || hasPacket {
                        if hasPacket { try await delivery.store.discard(saved.proposal.command) }
                        _ = try await client.report(status, .cancel)
                        item = nil
                    }
                case .rejected, .cancelled, .failed:
                    if hasPacket { try await delivery.store.discard(saved.proposal.command) }
                    item = nil
                }
            }
            if item == nil { defaults.removeObject(forKey: key) }
            guard isCurrent(revision) else { return }
            guard enabled else {
                try await client.publish([])
                // A publish withdrawal cancels pending work; any running QR job
                // is cancelled explicitly, including older orphaned candidates.
                let jobs = try await client.inbox()
                try await cancelObsoleteJobs(client, jobs: jobs, keeping: nil)
                try await delivery.clear()
                defaults.removeObject(forKey: key)
                offer = nil
                return
            }

            try await delivery.store.purgeExpired()
            let next = item.flatMap { $0.recipe == current ? $0 : nil } ?? ChartOffer(current)
            guard isCurrent(revision) else { return }
            defaults.set(try JSONEncoder().encode(next), forKey: key)
            offer = next
            try await client.publish([next.proposal])
            guard isCurrent(revision) else { return }
            let jobs = try await client.inbox()
            try await cancelObsoleteJobs(client, jobs: jobs, keeping: next.proposal)
            guard isCurrent(revision), allowRequests, next.recipe == current, offer?.proposal == next.proposal else { return }
            if let requested = jobs.first(where: { $0.proposal == next.proposal }) {
                switch requested.phase {
                case .accepted:
                    let preview = try await client.report(requested, .previewReady)
                    if isCurrent(revision) { presentRequest(preview) }
                case .pending:
                    if isCurrent(revision) { presentRequest(requested) }
                case .running:
                    // A running job without a protected packet cannot return a PNG.
                    _ = try await client.report(requested, .fail)
                    defaults.removeObject(forKey: key)
                    offer = nil
                    failed = true
                default: break
                }
            } else {
                #if CHART_RECONNECT
                try await readReconnect(client, next, revision)
                #endif
            }
        } catch { await handle(error) }
    }

    @MainActor private func cancelObsoleteJobs(_ client: BYOAHub, jobs: [AgentStatus], keeping: AgentProposal?) async throws {
        for job in jobs where job.proposal.tool == "create_qr" && job.proposal != keeping {
            do {
                _ = try await client.report(job, .cancel)
            } catch BYOAHub.Failure.server(409) {
                // A concurrent remote cancellation or completion may have won.
                let latest = try await client.recover(job.proposal)
                switch latest.phase {
                case .cancelled, .completed, .failed, .rejected: break
                default: throw BYOAHub.Failure.server(409)
                }
            }
        }
    }

    @MainActor private func resumeDelivery(_ job: AgentStatus, delivery: ChartQRDelivery, login: ChartLogin,
                                           client: BYOAHub) async throws {
        do {
            let sent = try await delivery.store.send(job.proposal, via: client)
            try await finishDelivery(sent, delivery: delivery, login: login)
        } catch let error as BYOAHub.Failure where error == .expired || error == .server(409) {
            // Allow recovery if the original upload succeeded before its reply
            // was lost. A still-running conflict cannot be safely redelivered.
            let latest = try await client.recover(job.proposal)
            if latest.phase == .completed {
                let verified = try await delivery.store.recover(job.proposal, via: client)
                try await finishDelivery(verified, delivery: delivery, login: login)
            } else {
                try await delivery.store.discard(job.proposal.command)
                if latest.phase == .running { _ = try await client.report(latest, .cancel) }
                failed = true
            }
        }
    }

    private func pngReceiptKey(_ proposal: AgentProposal) -> String {
        "chart.png.receipt." + proposal.command.uuidString
    }

    @discardableResult
    @MainActor private func clearSession(_ login: ChartLogin) async -> Bool {
        // A revoked session is a signed-out state. Preserve errors only if cleanup fails.
        failed = false
        connectionError = false
        refreshRequested = false
        invalidatePreview()
        receipt = nil
        registration = nil
        hub = nil
        deviceLogin = nil
        let key = "chart.offer." + login.account.uuidString
        UserDefaults.standard.removeObject(forKey: key)
        var cleared = true
        do {
            try await Task.detached { try HubKeychain.forget(login.connection, account: login.account) }.value
        } catch {
            cleared = false
        }
        do {
            try await ChartQRDelivery(login).clear()
        } catch {
            cleared = false
        }
        failed = !cleared
        return cleared
    }

    @MainActor private func disconnect() async {
        guard let login = currentLogin, let hub, !busy else { return }
        busy = true
        defer { finishBusy() }
        do {
            try await hub.revoke()
        } catch BYOAHub.Failure.server(401) {
            // The server has already invalidated the authorization.
        } catch BYOAHub.Failure.expired {
            // An expired server session cannot accept any further requests.
        } catch {
            await handle(error)
            return
        }
        disconnected = true
        await clearSession(login)
    }

    @MainActor private func handle(_ error: Error) async {
        guard let login = currentLogin else { return }
        if let reason = error as? BYOAHub.Failure, reason == .server(401) || reason == .expired {
            let ownsBusy = !busy
            if ownsBusy { busy = true }
            await clearSession(login)
            if ownsBusy { finishBusy() }
            return
        }
        guard !(error is CancellationError), !Task.isCancelled else { return }
        pending = nil
        #if CHART_RECONNECT
        reconnect = nil
        #endif
        failed = true
    }

    @MainActor private func restoreDeviceSession() async {
        guard active, login == nil, deviceLogin == nil, !disconnected, !connecting, !busy,
              let host = ChartDeviceAccount.host(),
              let device = try? ChartDeviceAccount.load(for: host) else { return }
        let account = ChartLogin(connection: host, account: device.id)
        do {
            guard let saved = try await account.restored() else {
                // Expired or missing credentials cannot authorize recovery.
                guard !connecting else { return }
                await clearSession(account)
                return
            }
            guard active, !connecting else { return }
            deviceLogin = account
            hub = saved
        } catch {
            connectionError = true
        }
    }

    @MainActor private func connectDevice() async {
        guard !connecting, visible, phase == .active, let host = ChartDeviceAccount.host() else { return }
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
            // A device ticket is issued only for this explicit approval, never
            // as an implicit refresh after the old authorization expired.
            let account = ChartLogin(connection: host, account: device.id)
            let ticket = try await BYOAHub.deviceTicket(to: host, product: "chart", keyID: device.keyID) {
                await MainActor.run { connectionRequest == request && visible && phase == .active }
            }
            guard connectionRequest == request, visible, phase == .active else { return }
            let connected = try await BYOAHub.connect(to: host, ticket: ticket)
            guard connectionRequest == request, visible, phase == .active else {
                try? await connected.revoke()
                return
            }
            // Invalidate any packet associated with an earlier session before
            // installing new credentials for this device account.
            guard await clearSession(account), connectionRequest == request, visible, phase == .active else {
                try? await connected.revoke()
                return
            }
            do {
                try await Task.detached { try HubKeychain.save(connected, account: account.account) }.value
            } catch {
                try? await connected.revoke()
                throw error
            }
            guard connectionRequest == request, visible, phase == .active else {
                try? await connected.revoke()
                await clearSession(account)
                return
            }
            disconnected = false
            deviceLogin = account
            hub = connected
            await refresh()
            await openManagerForRegistration(connected)
        } catch {
            if connectionRequest == request { connectionError = true }
        }
    }

    @MainActor private func openManagerForRegistration(_ connected: BYOAHub) async {
        guard active, !preparingRegistration, !completingRegistration, let login = currentLogin else { return }
        preparingRegistration = true
        defer { preparingRegistration = false }
        registration = nil
        connectionError = false
        let attempt = ChartRegistration()
        do {
            let status = try await connected.managementStatus(product: "chart")
            guard active, currentLogin?.account == login.account, ContinuousClock.now - attempt.started < .seconds(600) else { return }
            if status.managed {
                guard let url = BYOAManagement.openURL(product: "chart") else { return }
                connectionError = !(await UIApplication.shared.open(url))
                return
            }
            registration = attempt
            let url = URL(string: "bokkibyoa://prepare2/chart/\(attempt.request.uuidString)")!
            if !(await UIApplication.shared.open(url)) {
                registration = nil
                connectionError = true
            }
        } catch { connectionError = true }
    }

    @MainActor private func completeRegistrationIfReady() async {
        guard active, !completingRegistration, let attempt = registration,
              let response = attempt.response, let hub, currentLogin != nil else { return }
        completingRegistration = true
        defer {
            completingRegistration = false
            registration = nil
        }
        func valid() -> Bool {
            active && registration?.request == attempt.request &&
                ContinuousClock.now - attempt.started < .seconds(600)
        }
        do {
            guard valid() else { return }
            let status = try await hub.managementStatus(product: "chart")
            guard valid(), !status.managed else { return }
            let handoff = try ChartManagerHandoff(request: attempt.request, response: response)
            let challenge = try handoff.challenge()
            let value = try await hub.managementCode()
            guard valid() else { return }
            try handoff.save(value, for: challenge)
            let url = URL(string: "bokkibyoa://finish/chart/\(handoff.response)")!
            if !(await UIApplication.shared.open(url)) {
                handoff.discardReply()
                connectionError = true
            }
        } catch { connectionError = true }
    }

    @MainActor private func finishDelivery(_ status: AgentStatus, delivery: ChartQRDelivery, login: ChartLogin) async throws {
        guard status.phase == .completed, let result = status.result else { throw BYOAHub.Failure.invalidResponse }
        let defaults = UserDefaults.standard
        defaults.set(result.uuidString, forKey: pngReceiptKey(status.proposal))
        receipt = result
        if delivery.hasPacket(status.proposal) { try await delivery.store.discard(status.proposal.command) }
        defaults.removeObject(forKey: "chart.offer." + login.account.uuidString)
        offer = nil
        if active && allowRequests { refreshRequested = true }
    }

    @MainActor private func decide(_ client: BYOAHub, _ job: AgentStatus, _ approve: Bool) async {
        guard let login = currentLogin, allowRequests, !busy, let offer, pending == job, active else { return }
        busy = true
        pending = nil
        #if CHART_RECONNECT
        reconnect = nil
        #endif
        let revision = requestRevision
        if !approve {
            defer { finishBusy() }
            do {
                _ = try await client.report(job,.reject)
                UserDefaults.standard.removeObject(forKey: "chart.offer." + login.account.uuidString)
                self.offer = nil
                refreshRequested = true
            } catch { await handle(error) }
            return
        }
        await sendApproved(client, job, login, offer, revision)
    }

    @MainActor private func sendApproved(_ client: BYOAHub, _ job: AgentStatus, _ login: ChartLogin,
                                         _ offer: ChartOffer, _ revision: UUID) async {
        defer { finishBusy() }
        do {
            let delivery = try ChartQRDelivery(login)
            let running = try await client.begin(job, confirm: {
                offer.permits($0, current: current, approved: true)
            }, isCurrent: {
                offer.isCurrent($0, active: allowRequests && isCurrent(revision), latest: self.offer, current: current)
            })
            guard running.phase == .running,
                  offer.isCurrent(running.proposal, active: allowRequests && isCurrent(revision), latest: self.offer, current: current),
                  let qr = LookHandoff(current)?.qrImage() else {
                _ = try await client.report(running,.fail)
                return
            }
            let png = try ChartDelivery.png(qr)
            try await delivery.store.stage(running, png: png, expiresAt: Date().addingTimeInterval(3600))
            guard offer.isCurrent(running.proposal, active: allowRequests && isCurrent(revision), latest: self.offer, current: current) else {
                try await delivery.store.discard(running.proposal.command)
                _ = try await client.report(running, .cancel)
                return
            }
            try await resumeDelivery(running, delivery: delivery, login: login, client: client)
        } catch BYOAHub.Failure.server(409) {
            // A stale preview cannot be approved again. Reconcile the actual
            // server state before rotating the command.
            do {
                let latest = try await client.recover(job.proposal)
                if latest.phase == .pending { _ = try await client.report(latest, .cancel) }
            } catch { await handle(error); return }
            failed = true
            refreshRequested = true
        } catch { await handle(error) }
    }
}
#endif
