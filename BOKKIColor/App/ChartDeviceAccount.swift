#if canImport(BOKKIBYOA)
import BOKKIBYOA
import Foundation
import Security

struct ChartDeviceAccount: Codable, Sendable {
    let id: UUID
    let keyID: String

    static func host() -> AgentConnection? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "ChartBYOAHost") as? String,
              !value.contains("$(") else { return nil }
        return AgentConnection(host: value)
    }

    static func load(for host: AgentConnection) throws -> Self? {
        var query = key(host)
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw Failure.storage }
        return try JSONDecoder().decode(Self.self, from: data)
    }

    static func create(for host: AgentConnection) async throws -> Self {
        if let saved = try load(for: host) { return saved }
        let created = Self(id: UUID(), keyID: try await BYOAHub.makeDeviceKey())
        let values: [String: Any] = [kSecValueData as String: try JSONEncoder().encode(created),
                                     kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        let status = SecItemAdd(key(host).merging(values) { _, new in new } as CFDictionary, nil)
        if status == errSecDuplicateItem, let saved = try load(for: host) { return saved }
        guard status == errSecSuccess else { throw Failure.storage }
        return created
    }

    private static func key(_ host: AgentConnection) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.bokki.chart.byoa.device.v1." + host.host.lowercased(),
         kSecAttrAccount as String: "installation"]
    }

    enum Failure: Error { case storage }
}
#endif
