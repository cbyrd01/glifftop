/// A chord the Input menu sends to the host with one click: keys a Mac keeps for itself (⌘Tab,
/// ⌘Space) or that most Mac keyboards lack (Print Screen; Insert, which only an extended
/// keyboard's Help key sends). Labelled by the keys the host receives, as each host binds them
/// its own way; ⌘ is Super there.
public struct HostChord: Sendable, Equatable, Identifiable {
    /// evdev codes, pressed in this order and released in reverse.
    public let modifiers: [UInt32]
    /// The evdev code pressed once the modifiers are down.
    public let key: UInt32
    /// The host's keys, such as "Super+Tab".
    public let title: String
    /// The Mac chord that sends the same keys when the Mac lets it through, such as "⌘Tab".
    public let macEquivalent: String?

    public var id: String { title }

    /// The Send to the Host items, in menu order.
    public static let menu: [HostChord] = [
        HostChord(modifiers: [leftMeta], key: tab, title: "Super+Tab", macEquivalent: "⌘Tab"),
        HostChord(
            modifiers: [leftShift, leftMeta], key: tab, title: "Shift+Super+Tab", macEquivalent: "⇧⌘Tab"),
        HostChord(modifiers: [leftMeta], key: space, title: "Super+Space", macEquivalent: "⌘Space"),
        HostChord(modifiers: [], key: 99, title: "Print Screen", macEquivalent: nil),
        HostChord(modifiers: [], key: 110, title: "Insert", macEquivalent: nil),
    ]

    private static let leftMeta: UInt32 = 125
    private static let leftShift: UInt32 = 42
    private static let tab: UInt32 = 15
    private static let space: UInt32 = 57
}

extension InputController {
    /// What goes before a chord: an activation's nudge to `target` once input is released, as
    /// the host's focus may then be on another screen. Captured, or held off only by the menu
    /// the chord is chosen from, none: this window's activation gave its screen the focus, and a
    /// nudge could move it to the window under the host's pointer.
    public mutating func chordNudge(at target: (x: Double, y: Double)) -> [InputMessage] {
        isReleasable ? [] : nudge(at: target)
    }

    /// `chord`'s keys, exactly: whatever the host holds is let go first (a modifier held while
    /// clicking the menu is no part of the chord), then the modifiers and the key are pressed and
    /// released in reverse. Sent with a live picture (`hasLivePicture`), whether or not input is
    /// captured, as the menu is reachable only when the pointer is the Mac's. Pointer buttons
    /// stay held. As after a typed key, where the remote pointer is goes unknown: a binding such
    /// as Super+Tab can warp it.
    public mutating func send(_ chord: HostChord) -> InputResult {
        // A stalled link would deliver it late, and without a picture there's no screen for it.
        guard hasLivePicture else { return InputResult() }
        remoteAt = nil
        recentMotions = []
        let pressed = chord.modifiers + [chord.key]
        let messages =
            ledger.releaseAllKeys()
            + pressed.flatMap { ledger.press(key: $0) }
            + pressed.reversed().compactMap { ledger.release(key: $0) }
        return InputResult(consumed: true, messages: messages)
    }
}
