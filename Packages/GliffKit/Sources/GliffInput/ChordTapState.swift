/// What the system shortcuts' tap does with one key event.
public enum TapDecision: Sendable, Equatable {
    /// Let it go on, to the Mac or the app in front.
    case pass
    /// Swallow it and post a copy to Glifftop alone.
    case repost
}

/// The tap's swallow-and-repost rule, in one queue. A taken chord key's down is re-posted, and
/// so are its repeats and up. Its re-posts may arrive after events the tap passed, so while the
/// queue is open (from a taken down until no chord key is held and ⇧ ⌃ ⌥ ⌘ are all up) every
/// modifier change is re-posted too: the chord's keys and modifiers reach the app in the order
/// typed. Other keys always pass, and may overtake a re-post still in flight.
///
/// A chord that passes (the Mac's, over the chrome) lets go of the held keys, so their ups pass
/// in order with ⌘'s, and closes the queue; chords stay the Mac's until ⌘ is up (or pressed
/// afresh, its release unseen): its switcher, open while ⌘ is held, must see ⌘'s release.
public struct ChordTapState: Sendable {
    private static let modifiers: MacModifierFlags = [.shift, .control, .option, .command]

    private let table: [SystemChord]
    /// Chord keys whose down was re-posted, until their up.
    private var held = MacChordKeys()
    public private(set) var isQueueOpen = false
    /// A chord went to the Mac with ⌘ still held.
    private var commandIsTheMacs = false

    public init(table: [SystemChord] = SystemChord.taken) {
        self.table = table
    }

    /// `taking`: a fresh chord key-down may be taken where it happened (Capture, or over the
    /// picture).
    public mutating func take(_ event: MacKeyEvent, taking: Bool) -> TapDecision {
        if MacKeyTranslator.freshlyPressedModifier(event) == .command { commandIsTheMacs = false }
        let decision: TapDecision
        if SystemChord.takes(event, from: table) {
            if taking, !commandIsTheMacs {
                held.hold(event.keyCode)
                isQueueOpen = true
                decision = .repost
            } else {
                held = MacChordKeys()
                (commandIsTheMacs, isQueueOpen) = (true, false)
                decision = .pass
            }
        } else if event.kind == .flagsChanged {
            decision = isQueueOpen ? .repost : .pass
        } else {
            // A held key's repeat or up; a held key pressed afresh (its up went elsewhere) is
            // let go and passes, decided anew.
            decision = held.take(event) ? .repost : .pass
        }
        if !event.modifiers.contains(.command) { commandIsTheMacs = false }
        if decision == .repost, held.isEmpty, event.modifiers.isDisjoint(with: Self.modifiers) {
            isQueueOpen = false
        }
        return decision
    }

    /// ⌘ is down, pressed while the tap saw nothing: it may hold the Mac's switcher open, so
    /// chords stay the Mac's until ⌘ is up.
    public mutating func commandWentDownUnseen() {
        reset()
        commandIsTheMacs = true
    }

    /// Nothing held, the queue closed. A ⌘ hold the Mac has stays the Mac's until an event
    /// without ⌘, or a fresh press of either ⌘ (its release went by unseen).
    public mutating func reset() {
        held = MacChordKeys()
        isQueueOpen = false
    }
}
