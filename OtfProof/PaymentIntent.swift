import AppIntents

/// For the Shortcuts automation that runs after a card tap: it takes the transaction's fields
/// as they are, so no link has to be put together by hand. It only opens the filled-in form.
struct LogCardPaymentIntent: AppIntent {
    static var title: LocalizedStringResource = "Log a card payment"
    static var description = IntentDescription("Opens OTF with the expense filled in. Nothing is saved until you tap Save.")
    static var openAppWhenRun = true

    @Parameter(title: "Amount") var amount: String?
    @Parameter(title: "Merchant") var merchant: String?
    @Parameter(title: "Card") var card: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Log a card payment of \(\.$amount) at \(\.$merchant) with \(\.$card)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        Bridge.shared.openPay(PayLink.query(amount: amount, merchant: merchant, card: card, at: Date()))
        return .result()
    }
}
