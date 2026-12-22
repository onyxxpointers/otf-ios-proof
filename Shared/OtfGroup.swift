import Foundation

enum OtfGroup {
    static let id = AppGroup.resolve(base: "group.otf.proof")
    static let defaults = UserDefaults(suiteName: id)
    static var container: URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) }
}
