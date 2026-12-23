import Foundation

/// The icons in the asset catalog. `name` is nil for the main one.
struct IconChoice: Identifiable, Equatable {
    let name: String?
    let label: String

    var id: String { name ?? "AppIcon" }
    var preview: String { "Preview" + id }

    static let all: [IconChoice] = [IconChoice(name: nil, label: "Main")]
        + (1...6).map { IconChoice(name: "AppIconAlt\($0)", label: "Icon \($0)") }

    static func label(for name: String?) -> String {
        all.first { $0.name == name }?.label ?? "Main"
    }
}
