import Foundation

/// The test app's three answers in plain words.
enum SpikeVerdict {
    static func health(signed: Bool, steps: String?) -> String {
        guard signed else { return "Health: NOT OK. Not signed for HealthKit." }
        guard let steps else { return "Health: tap Read steps to check." }
        return steps.isEmpty ? "Health: NOT OK. No steps readable." : "Health: OK. Read \(steps) steps."
    }

    static func widgetGroup(appCanOpen: Bool, widgetSawIt: Bool) -> String {
        guard appCanOpen else { return "Widget group: NOT OK. The app cannot open it." }
        return widgetSawIt ? "Widget group: OK." : "Widget group: add the OTF Spike widget to check."
    }

    static func buttons(taps: Int) -> String {
        taps > 0 ? "Buttons: OK." : "Buttons: start the Live Activity and tap it to check."
    }
}
