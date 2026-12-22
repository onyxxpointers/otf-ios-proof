import Foundation
import Security

/// The sync code lives in the app's own keychain. The widget process never needs it:
/// the intents that talk to the backend are `LiveActivityIntent`s, which the system
/// performs in the app's process. No shared access group, so re-signing cannot break it
/// by renaming one. If the signing team changes the item is simply read again from the web app.
enum SyncCode {
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "app.otf.proof.synccode",
         kSecAttrAccount as String: "owner"]
    }

    /// Returns true when the code is new or different.
    @discardableResult
    static func store(_ code: String) -> Bool {
        guard !code.isEmpty, code != read() else { return false }
        SecItemDelete(query as CFDictionary)
        var add = query
        add[kSecValueData as String] = Data(code.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    static func read() -> String? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Earlier builds kept the code in the app group's UserDefaults.
    static func migrate(from defaults: UserDefaults?) {
        guard let old = defaults?.string(forKey: "otfCode"), !old.isEmpty else { return }
        if read() == nil { store(old) }
        if read() != nil { defaults?.removeObject(forKey: "otfCode") }
    }
}
