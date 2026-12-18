import Foundation
import LocalAuthentication
import Security

enum OtfFace {
    static let service = "app.otf.proof.passcode"
    static let account = "owner"
    static var tried = false

    static func savePasscode(_ p: String) {
        let data = Data(p.utf8)
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
        SecItemDelete(q as CFDictionary)
        var add = q
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }

    static func readPasscode() -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account, kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    static func markInstall() {
        guard let code = RingSync.group?.string(forKey: "otfCode"), !code.isEmpty, let u = URL(string: RingSync.syncURL + "/installmark") else { return }
        var req = URLRequest(url: u)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["code": code, "build": (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "1"])
        URLSession.shared.dataTask(with: req).resume()
    }

    static func attemptUnlock() {
        guard !tried, let p = readPasscode() else { return }
        let ctx = LAContext()
        var err: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &err) else { return }
        tried = true
        ctx.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: "Unlock your OTF dash") { ok, _ in
            guard ok else { tried = false; return }
            let esc = p.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
            DispatchQueue.main.async {
                BridgeHolder.shared.bridge.web?.evaluateJavaScript("window.otfNativeUnlock && window.otfNativeUnlock(\"" + esc + "\")", completionHandler: nil)
            }
        }
    }
}