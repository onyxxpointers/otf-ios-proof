import AppIntents

/// For an automation that runs a renewal and then this. The app cannot check the renewal, so
/// it is recorded as a report and never as a known date.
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
