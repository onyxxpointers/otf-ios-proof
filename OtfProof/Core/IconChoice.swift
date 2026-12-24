import Foundation

/// Whether the app offers to change its icon. On in the builds project.yml makes.
enum IconSwitch {
    static var offered: Bool {
        #if ICON_PICKER
        return true
        #else
        return false
        #endif
    }
}

/// The designs in the asset catalog. Which one is the main icon is decided at build time
/// (project.yml) and read back from Info.plist.
struct IconChoice: Identifiable, Equatable {
    let id: String
    let label: String

    var preview: String { "Preview" + id }
    /// What `setAlternateIconName` wants: nil for the main icon.
    func alternateName(primary: String) -> String? { id == primary ? nil : id }

    static let all: [IconChoice] = ["Centre circle", "Blue", "Floodlights", "Blocks", "Shot", "Crest",
                                    "Goal", "Rings", "Sunrise", "Corner flag", "Pin", "Tactics"]
        .enumerated().map { IconChoice(id: String(format: "Icon%02d", $0.offset + 1), label: $0.element) }

    static func primaryName(info: [String: Any]) -> String {
        let icons = info["CFBundleIcons"] as? [String: Any]
        let primary = icons?["CFBundlePrimaryIcon"] as? [String: Any]
        return primary?["CFBundleIconName"] as? String ?? ""
    }

    static func label(alternate name: String?, primary: String) -> String {
        all.first { $0.id == (name ?? primary) }?.label ?? "Main"
    }
}
