/// The main thread's promise that it is alive: renewed every 50 ms while the tap is armed, and
/// the tap passes everything once it lapses. A hung Glifftop gives the Mac its shortcuts back
/// within `length`. Times are `Duration`s since an origin the caller picks.
public struct ChordTapLease: Sendable {
    public static let length: Duration = .milliseconds(150)

    private var renewal: Duration?

    public init() {}

    public mutating func renew(at now: Duration) { renewal = now }

    public mutating func end() { renewal = nil }

    /// Renewed less than `length` ago; never renewed, or ended, is stale.
    public func isFresh(at now: Duration) -> Bool {
        guard let renewal else { return false }
        return now < renewal + Self.length
    }
}
