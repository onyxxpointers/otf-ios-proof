import Foundation
import LocalAuthentication
import Security
import UIKit

@MainActor
enum OtfFace {
    static let service = "app.otf.proof.passcode"
    static let account = "owner"
    static var gate = AuthGate()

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
        guard let code = SyncCode.read(),
              let body = try? JSONSerialization.data(withJSONObject: ["code": code, "build": (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "1"]),
              let req = Backend.request("/installmark", code: code, body: body) else { return }
        Task { _ = try? await Backend.send(req) }
    }

    /// `unlock` receives the passcode after a successful match.
    static func attemptUnlock(_ unlock: @escaping @MainActor (String) -> Void) {
        guard UIApplication.shared.applicationState == .active, let p = readPasscode() else { return }
        let ctx = LAContext()
        var err: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &err), gate.begin() else { return }
        ctx.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: "Unlock your OTF dash") { ok, _ in
            Task { @MainActor in
                gate.finish()
                if ok { unlock(p) }
            }
        }
    }
}
