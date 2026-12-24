import Foundation

/// Changing the icon from inside the app is left out of the app the owner gets: in testing
/// the app stopped responding once the change began. Build with ICON_PICKER to offer it.
enum IconSwitch {
    static var offered: Bool {
        #if ICON_PICKER
        return true
        #elseif targetEnvironment(simulator)
        return ProcessInfo.processInfo.environment["OTF_ICON_PICKER"] == "1"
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
