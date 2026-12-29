import SwiftUI

/// The icon grid, opened from the page.
@MainActor
final class IconSheet: ObservableObject {
    static let shared = IconSheet()
    @Published var shown = false
    /// Only a test changes it, to have the picker rebuilt.
    @Published var redraw = 0

    func open() { shown = IconSwitch.offered }
}
