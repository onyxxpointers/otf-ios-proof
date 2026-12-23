import Foundation

/// Free re-signers may rename app groups (for example `group.otf.proof.TEAMID`), so the
/// identifier has to be discovered at runtime. App and widget run the same rule and
/// therefore agree on the result.
enum AppGroup {
    /// - altGroups: `ALTAppGroups` from Info.plist (written by AltStore and Impactor).
    /// - profileGroups: groups in this bundle's provisioning profile (any re-signer).
    static func resolve(base: String, altGroups: [String], profileGroups: [String], isAccessible: (String) -> Bool) -> String {
        for candidates in [altGroups, profileGroups] {
            let usable = candidates.filter(isAccessible)
            // The original name, or the original name plus a suffix.
            let derived = usable.filter { $0 == base || $0.hasPrefix(base + ".") }
            if let best = derived.min(by: { ($0.count, $0) < ($1.count, $1) }) { return best }
            // siboot names it after the app: `group.app.otf.proof.TEAM`.
            let resigned = "group.app." + base.dropFirst("group.".count) + "."
            if let best = usable.filter({ $0.hasPrefix(resigned) }).min(by: { ($0.count, $0) < ($1.count, $1) }) { return best }
            // Renamed beyond recognition: only unambiguous if there is exactly one.
            if usable.count == 1 { return usable[0] }
        }
        return base
    }

    static func resolve(base: String, bundle: Bundle = .main) -> String {
        resolve(base: base,
                altGroups: bundle.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] ?? [],
                profileGroups: ProvisionProfile.load(from: bundle)?.appGroups ?? [],
                isAccessible: { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) != nil })
    }
}
