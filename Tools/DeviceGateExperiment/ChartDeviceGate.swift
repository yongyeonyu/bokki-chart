#if canImport(BOKKIBYOA)
import SwiftUI
import BOKKIBYOA
import CommonCrypto
import CryptoKit
import LocalAuthentication
import Security

struct ChartCredential: Codable {
    enum Failure: Error { case unavailable, invalid }
    private let salt: Data
    private let proof: Data
    var faceState: Data?
    var failures = 0
    var retry = Date.distantPast

    static func valid(_ value: String) -> Bool {
        value.utf8.count == 6 && value.utf8.allSatisfy { (48...57).contains($0) }
    }

    private static func derive(_ value: String, salt: Data) throws -> SymmetricKey {
        guard valid(value), salt.count == 16 else { throw Failure.invalid }
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = salt.withUnsafeBytes { buffer in
            CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), value, 6,
                buffer.bindMemory(to: UInt8.self).baseAddress, 16,
                CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 600_000, &bytes, 32)
        }
        guard status == kCCSuccess else { throw Failure.unavailable }
        return SymmetricKey(data: bytes)
    }

    init(_ value: String, repeatValue: String) throws {
        guard value == repeatValue else { throw Failure.invalid }
        var random = [UInt8](repeating: 0, count: 16)
        guard SecRandomCopyBytes(kSecRandomDefault, 16, &random) == errSecSuccess else { throw Failure.unavailable }
        salt = Data(random)
        proof = Data(HMAC<SHA256>.authenticationCode(for: salt, using: try Self.derive(value, salt: salt)))
    }

    mutating func verify(_ value: String, now: Date) throws -> Bool {
        guard now >= retry else { return false }
        let ok = HMAC<SHA256>.isValidAuthenticationCode(proof, authenticating: salt,
                                                       using: try Self.derive(value, salt: salt))
        failures = ok ? 0 : min(10, failures + 1)
        retry = failures < 5 ? .distantPast : now.addingTimeInterval(30 * pow(2, Double(failures - 5)))
        return ok
    }
}

private enum ChartVault {
    static func query(_ name: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "chart.byoa.local.v1",
         kSecAttrAccount as String: name]
    }

    static func read<T: Decodable>(_ name: String) throws -> T? {
        var q = query(name)
        q[kSecReturnData as String] = true
        var item: CFTypeRef?
        let result = SecItemCopyMatching(q as CFDictionary, &item)
        if result == errSecItemNotFound { return nil }
        guard result == errSecSuccess, let data = item as? Data else { throw ChartCredential.Failure.unavailable }
        return try JSONDecoder().decode(T.self, from: data)
    }

    static func save<T: Encodable>(_ value: T, _ name: String, new: Bool = false) throws {
        let q = query(name)
        let fields: [String: Any] = [kSecValueData as String: try JSONEncoder().encode(value),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        let status = new ? SecItemAdd(q.merging(fields) { _, b in b } as CFDictionary, nil)
            : SecItemUpdate(q as CFDictionary, fields as CFDictionary)
        guard status == errSecSuccess else { throw ChartCredential.Failure.unavailable }
    }
}

private struct ChartIdentity: Codable {
    let account: UUID
    let key: String
}

@MainActor
struct ChartDeviceGate: View {
    // Inject only a trusted, provisioned Chart origin. Production remains disabled.
    var host: AgentConnection? = nil
    @Environment(\.scenePhase) private var phase
    @State private var record: ChartCredential?
    @State private var first = ""
    @State private var second = ""
    @State private var face = false
    @State private var ready = false
    @State private var busy = false
    @State private var notice = ""
    @State private var permit: UUID?
    @State private var generation = UUID()
    @State private var login: ChartLogin?
    @State private var context: LAContext?

    private func faceContext() -> LAContext? {
        let c = LAContext()
        c.localizedFallbackTitle = ""
        guard c.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil),
              c.biometryType == .faceID, c.evaluatedPolicyDomainState != nil else { return nil }
        return c
    }

    var body: some View {
        Group {
            if permit != nil && phase == .active {
                ChartAgentView(login: login)
            } else if phase == .active {
                Form {
                    Section {
                        if ready {
                            SecureField("BYOA PIN", text: $first).accessibilityIdentifier("agent.pin")
                            if record == nil {
                                SecureField("PIN 확인", text: $second).accessibilityIdentifier("agent.confirm")
                                if faceContext() != nil { Toggle("Face ID", isOn: $face) }
                            }
                            Button(record == nil ? "PIN 설정" : "잠금 해제") { verify() }
                                .accessibilityIdentifier("agent.unlock")
                                .disabled(!ChartCredential.valid(first) || (record == nil && !ChartCredential.valid(second)))
                            if record?.faceState != nil {
                                Button("Face ID") { verify(biometric: true) }
                            }
                        } else { Button("다시 시도") { load() } }
                    } footer: { Text("BYOA 전용 숫자 6자리입니다. 이 기기에서만 확인합니다.") }
                    if !notice.isEmpty { Text(notice) }
                }.keyboardType(.numberPad).disabled(busy).navigationTitle("AI Agents")
            } else { Color.clear }
        }
        .onAppear { load() }
        .onDisappear { lock() }
        .onChange(of: phase) { _, next in
            if next == .background || (next == .inactive && context == nil) { lock() }
            if next == .active && !ready { load() }
        }
    }

    private func lock() {
        context?.invalidate()
        context = nil
        generation = UUID()
        first = ""; second = ""; permit = nil; login = nil; ready = false; busy = false
    }

    private var isolatedTest: Bool {
        #if DEBUG && targetEnvironment(simulator)
        return host == nil && ProcessInfo.processInfo.arguments.contains("-chartEphemeralGate")
        #else
        return false
        #endif
    }

    private func load() {
        if isolatedTest { ready = true; return }
        do {
            record = try ChartVault.read("gate")
            ready = true
        } catch { ready = false; notice = "기기 잠금을 해제하고 다시 시도하세요." }
    }

    private func verify(biometric: Bool = false) {
        guard !busy, ready, phase == .active else { return }
        let a = first, b = second, epoch = generation
        first = ""; second = ""; busy = true
        Task {
            defer { if generation == epoch { busy = false; context = nil } }
            do {
                let saved: ChartCredential? = isolatedTest ? record : try ChartVault.read("gate")
                if biometric {
                    guard let state = saved?.faceState, let c = faceContext(), c.evaluatedPolicyDomainState == state
                    else { throw ChartCredential.Failure.invalid }
                    context = c
                    guard try await c.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,
                        localizedReason: "BYOA 잠금 해제"), c.evaluatedPolicyDomainState == state
                    else { throw ChartCredential.Failure.invalid }
                } else if var stored = saved {
                    guard stored.retry <= Date() else { notice = "잠시 후 다시 시도하세요."; return }
                    let ok = try stored.verify(a, now: Date())
                    if !isolatedTest { try ChartVault.save(stored, "gate") }
                    record = stored
                    guard ok else { notice = "PIN을 확인하세요."; return }
                } else {
                    var created = try ChartCredential(a, repeatValue: b)
                    if face { created.faceState = faceContext()?.evaluatedPolicyDomainState }
                    if !isolatedTest { try ChartVault.save(created, "gate", new: true) }
                    record = created
                }
                guard generation == epoch, phase == .active else { return }
                if let host {
                    let slot = "device." + host.host.lowercased()
                    let identity: ChartIdentity
                    if let value: ChartIdentity = try ChartVault.read(slot) { identity = value }
                    else {
                        identity = ChartIdentity(account: UUID(), key: try await BYOAHub.makeDeviceKey())
                        try ChartVault.save(identity, slot, new: true)
                    }
                    guard generation == epoch, phase == .active else { return }
                    login = ChartLogin(connection: host, account: identity.account) {
                        try await BYOAHub.deviceTicket(to: host, product: "chart", keyID: identity.key) {
                            await MainActor.run { permit == epoch && phase == .active }
                        }
                    }
                }
                notice = ""
                permit = epoch
            } catch {
                if generation == epoch { notice = "확인하지 못했습니다. PIN과 기기 상태를 확인하세요." }
            }
        }
    }
}
#endif
