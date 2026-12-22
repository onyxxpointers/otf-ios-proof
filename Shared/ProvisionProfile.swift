import Foundation

/// The parts of `embedded.mobileprovision` the app cares about. The file is a CMS
/// envelope with an XML plist inside; re-signers write it, simulator builds have none.
struct ProvisionProfile {
    let expiration: Date?
    let entitlements: [String: Any]

    init?(data: Data) {
        guard let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
              let plist = try? PropertyListSerialization.propertyList(from: data.subdata(in: start.lowerBound..<end.upperBound), options: [], format: nil),
              let dict = plist as? [String: Any] else { return nil }
        expiration = dict["ExpirationDate"] as? Date
        entitlements = dict["Entitlements"] as? [String: Any] ?? [:]
    }

    var appGroups: [String] { entitlements["com.apple.security.application-groups"] as? [String] ?? [] }

    static func load(from bundle: Bundle = .main) -> ProvisionProfile? {
        let url = bundle.bundleURL.appendingPathComponent("embedded.mobileprovision")
        guard let data = try? Data(contentsOf: url) else { return nil }
        return ProvisionProfile(data: data)
    }
}
