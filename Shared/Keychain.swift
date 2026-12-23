import Foundation
import Security
import Kit

/// Schlüsselbund: nur auf diesem Gerät, erst nach dem ersten Entsperren lesbar.
/// Token der App in der eigenen Gruppe; was das Widget braucht (Hostnamen und Zustand, kein Token) in der gemeinsamen.
enum Keychain {
    static let shared = "ZL473TCU8U.net.dnsip.app.shared"
    private static let service = "net.dnsip.app"

    private static func query(_ account: String, _ group: String?) -> [String: Any] {
        var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
        if let group { q[kSecAttrAccessGroup as String] = group }
        return q
    }

    static func read(_ account: String, group: String? = nil) -> Data? {
        var q = query(account, group)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        return SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess ? out as? Data : nil
    }

    static func write(_ data: Data?, _ account: String, group: String? = nil) {
        SecItemDelete(query(account, group) as CFDictionary)
        guard let data else { return }
        var q = query(account, group)
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(q as CFDictionary, nil)
    }
}

/// Stand für das Widget: {"signed_in", "locked", "hosts": […]}
enum Snapshot {
    static func write(signedIn: Bool, locked: Bool, hosts: [DnsHost]) {
        let keys = ["id", "name", "ipv4", "ipv6", "paused", "monitor_hours", "last_ip_update", "created"]
        let short = DnsHost.sorted(hosts).prefix(20).map { h -> JSON in .object(Dictionary(uniqueKeysWithValues: keys.map { ($0, h.json[$0]) })) }
        Keychain.write(JSON.object(["signed_in": JSON(signedIn), "locked": JSON(locked), "hosts": .array(locked ? [] : short),
                                    "summary_only": .array(locked ? short.map { h in ["id": h["id"], "ipv4": h["ipv4"].exists ? "x" : nil, "paused": h["paused"],
                                        "monitor_hours": h["monitor_hours"], "last_ip_update": h["last_ip_update"], "created": h["created"]] } : [])]).data, "widget", group: Keychain.shared)
    }

    static func read() -> JSON { Keychain.read("widget", group: Keychain.shared).flatMap(JSON.init(data:)) ?? [:] }
}
