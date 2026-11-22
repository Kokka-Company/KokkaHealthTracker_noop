#if os(iOS)
import Foundation
import Security
import WhoopStore

/// Local configuration for the Experimental, default-off self-hosted push (docs/PUSH_PROTOCOL.md).
/// The endpoint and the enable flag live in UserDefaults; the bearer token lives only in the Keychain.
enum SelfHostedPushSettings {
    static let enabledKey = "kokka.push.enabled"
    static let endpointKey = "kokka.push.endpoint"
    static let sourceIdKey = "kokka.push.sourceId"
    static let lastSuccessKey = "kokka.push.lastSuccessAt"
    static let lastStatusKey = "kokka.push.lastStatus"
    /// The dashboard account's email, shown on the Today board's profile area. Display-only local
    /// metadata: entered by the user (or saved from a pairing response) and never transmitted.
    static let accountEmailKey = "kokka.push.accountEmail"

    private static var defaults: UserDefaults { .standard }

    static var isEnabled: Bool { defaults.bool(forKey: enabledKey) }

    static var endpoint: String { defaults.string(forKey: endpointKey) ?? "" }

    /// Random per-install UUID, generated on first use. Not an account or user identity.
    static var sourceId: String {
        if let existing = defaults.string(forKey: sourceIdKey), PushProtocol.isCanonicalUUID(existing) {
            return existing
        }
        let fresh = UUID().uuidString.lowercased()
        defaults.set(fresh, forKey: sourceIdKey)
        return fresh
    }

    /// The validated destination plus its token, or nil when either is missing or the URL is refused.
    static func configuredDestination() -> (endpoint: PushEndpointPolicy.Endpoint, token: String)? {
        guard case .success(let endpoint) = PushEndpointPolicy.validate(endpoint),
              let token = SelfHostedPushTokenStore.load(), !token.isEmpty else { return nil }
        return (endpoint, token)
    }
}

/// Keychain storage for the receiver's bearer token: one generic-password item, readable after first
/// unlock so a background offload can still export, and never synced off this device.
enum SelfHostedPushTokenStore {
    private static let service = "com.kokkaco.noop.selfhostedpush"
    private static let account = "bearer-token"

    private static var baseQuery: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    @discardableResult
    static func save(_ token: String) -> Bool {
        SecItemDelete(baseQuery as CFDictionary)
        var attrs = baseQuery
        attrs[kSecValueData as String] = Data(token.utf8)
        attrs[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(attrs as CFDictionary, nil) == errSecSuccess
    }

    static func load() -> String? {
        var query = baseQuery
        query[kSecReturnData as String] = kCFBooleanTrue
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func clear() { SecItemDelete(baseQuery as CFDictionary) }

    static var hasToken: Bool { !(load() ?? "").isEmpty }
}

/// Per-namespace progress in UserDefaults: the 14 per-day hashes per device scope and the set of device
/// scopes ever considered. The namespace is already a SHA-256 of (sourceId, endpoint, version,
/// receiverStateId), so no URL is stored as a key. All values are local metadata, never transmitted.
final class UserDefaultsPushProgressStore: PushProgressStore, @unchecked Sendable {
    private let defaults: UserDefaults
    private let prefix = "kokka.push.progress."

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    private func hashesKey(_ namespace: String) -> String { prefix + namespace + ".dailyMetric" }
    private func devicesKey(_ namespace: String) -> String { prefix + namespace + ".devices" }

    func dayHashes(namespace: String, deviceId: String) -> [String: String] {
        let all = defaults.dictionary(forKey: hashesKey(namespace)) as? [String: [String: String]]
        return all?[deviceId] ?? [:]
    }

    func saveDayHashes(_ hashes: [String: String], namespace: String, deviceId: String) {
        var all = defaults.dictionary(forKey: hashesKey(namespace)) as? [String: [String: String]] ?? [:]
        all[deviceId] = hashes
        defaults.set(all, forKey: hashesKey(namespace))
    }

    func knownDeviceIds(namespace: String) -> Set<String> {
        Set(defaults.stringArray(forKey: devicesKey(namespace)) ?? [])
    }

    func rememberDeviceIds(_ ids: Set<String>, namespace: String) {
        let merged = knownDeviceIds(namespace: namespace).union(ids)
        defaults.set(merged.sorted(), forKey: devicesKey(namespace))
    }
}
#endif
