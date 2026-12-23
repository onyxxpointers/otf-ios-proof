import AppIntents

/// Put after SideStore's "Refresh All Apps" in the nightly shortcut. A failed refresh stops
/// the shortcut before this action, but the app cannot check that, so it is recorded as a
/// report and never as a known date.
struct RenewalDoneIntent: AppIntent {
    static var title: LocalizedStringResource = "Renewal done"
    static var description = IntentDescription("Tells OTF that the renewal before this action finished.")
    static var openAppWhenRun = false
    static var authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let sentence = await RenewalCenter.recordShortcutReport()
        return .result(dialog: "\(sentence)")
    }
}
