/// At most one Face ID attempt per foreground activation, never two at once. The system
/// sheet itself makes the app inactive and active again, so only going to the
/// background re-arms the gate.
struct AuthGate {
    private(set) var attempted = false
    private(set) var inFlight = false

    mutating func begin() -> Bool {
        guard !attempted, !inFlight else { return false }
        attempted = true
        inFlight = true
        return true
    }

    mutating func finish() { inFlight = false }
    mutating func enteredBackground() { attempted = false }
}
