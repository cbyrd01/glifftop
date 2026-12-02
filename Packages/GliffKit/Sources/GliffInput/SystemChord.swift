/// A Mac system shortcut the optional event tap can take for the host: a key pressed with at
/// least these modifiers. `keyCode` is the raw Mac virtual key code, as the tap reads it (a
/// `CGEvent` isn't made positional); no code here is one of the ISO keyboard's two swapped keys.
public struct SystemChord: Sendable, Equatable {
    public var keyCode: UInt16
    /// Device-independent modifiers that must be held; others (⇧ ⌃ ⌥ ⌘, Caps Lock, Fn) may be.
    public var requires: MacModifierFlags

    public init(keyCode: UInt16, requires: MacModifierFlags) {
        self.keyCode = keyCode
        self.requires = requires
    }

    /// A key-down of this key, fresh or repeated, with the required modifiers held.
    public func matches(_ event: MacKeyEvent) -> Bool {
        guard case .down = event.kind else { return false }
        return event.keyCode == keyCode && event.modifiers.isSuperset(of: requires)
    }

    /// ⌘Tab: the Dock's app switcher.
    public static let commandTab = SystemChord(keyCode: 48, requires: .command)
    /// ⌘Space: Spotlight, on most Macs.
    public static let commandSpace = SystemChord(keyCode: 49, requires: .command)

    /// What the tap takes: ⌘Tab and ⌘Space, with any of ⇧, ⌃, ⌥.
    public static let taken: [SystemChord] = [.commandTab, .commandSpace]

    /// Never taken, whatever a table holds: ⇧Esc (release input), the tab chord ⇧⌘[ and ⇧⌘],
    /// ⌘⌥Esc (Force Quit), ⌃⌘Q (Lock Screen) and ⌘Q.
    public static let neverTaken: [SystemChord] = [
        SystemChord(keyCode: MacKeyTranslator.escape, requires: .shift),
        SystemChord(keyCode: 33, requires: [.command, .shift]),
        SystemChord(keyCode: 30, requires: [.command, .shift]),
        SystemChord(keyCode: MacKeyTranslator.escape, requires: [.command, .option]),
        SystemChord(keyCode: 12, requires: [.control, .command]),
        SystemChord(keyCode: 12, requires: .command),
    ]

    /// A fresh key-down of a chord in `table` that none of `neverTaken` matches.
    public static func takes(_ event: MacKeyEvent, from table: [SystemChord] = taken) -> Bool {
        guard event.kind == .down(isRepeat: false) else { return false }
        return table.contains { $0.matches(event) } && !neverTaken.contains { $0.matches(event) }
    }
}
