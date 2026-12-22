/// Re-signers that change the bundle id also rewrite BGTaskSchedulerPermittedIdentifiers,
/// so the identifier to register is whatever Info.plist says now.
enum TaskIdentifier {
    static func resolve(permitted: [String], suffix: String, fallback: String) -> String {
        permitted.first { $0.hasSuffix(suffix) } ?? fallback
    }
}
