/// Whether the system shortcuts' tap exists: only while armed. Revoking Accessibility from an
/// app whose event tap exists can stop the Mac's keyboard input until logout (a macOS bug, even
/// for a tap that passes everything), so a disarm always ends with no tap, and arming makes a
/// fresh one.
public struct ChordTapPresence: Sendable, Equatable {
    public enum Change: Sendable, Equatable {
        case create
        case remove
    }

    /// A tap exists.
    public private(set) var exists = false
    /// macOS refused the last tap asked for, so Settings says Accessibility is needed: until a
    /// tap is made, even once the permission is read again.
    public private(set) var refused = false
    /// The permission was read again since the last refusal: one more tap may be asked for.
    private var retry = false

    /// A tap may be asked for: none refused, or the permission read again since.
    public var mayCreate: Bool { !refused || retry }

    public init() {}

    /// What makes a tap exist exactly while `armed`: nil when nothing changes. A `.create` waits
    /// for `created(_:)`; a `.remove` is done.
    public mutating func change(armed: Bool) -> Change? {
        if armed {
            guard !exists, mayCreate else { return nil }
            retry = false
            return .create
        }
        guard exists else { return nil }
        exists = false
        return .remove
    }

    /// The answer to a `.create`: the tap was made, or macOS refused it.
    public mutating func created(_ made: Bool) {
        (exists, refused) = (made, !made)
    }

    /// The permission was read again: a refused tap may be asked for once more.
    public mutating func permissionRead() { retry = refused }
}
