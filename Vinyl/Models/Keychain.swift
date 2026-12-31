import Foundation
import Security

enum Keychain {
    static func get(_ k: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: k,
                                kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
    static func set(_ v: String?, _ k: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: k]
        SecItemDelete(q as CFDictionary)
        if let v { var a = q; a[kSecValueData as String] = Data(v.utf8); SecItemAdd(a as CFDictionary, nil) }
    }
}

/// Silently deletes what earlier builds stored for a service Lunara no longer offers.
enum LegacyCleanup {
    static func run() {
        Keychain.set(nil, "spotify.refresh")
        let d = UserDefaults.standard
        d.removeObject(forKey: "connectedProviders")
        d.removeObject(forKey: "pquery")
        if d.string(forKey: Pref.lastProvider) != ProviderKind.appleMusic.rawValue { d.removeObject(forKey: Pref.lastProvider) }
    }
}
