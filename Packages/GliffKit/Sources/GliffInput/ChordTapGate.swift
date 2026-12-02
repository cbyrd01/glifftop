import Synchronization

/// A key event as the tap saw it: the key, where the pointer was (global display
/// coordinates), and whether it is the tap's own re-post.
public struct TapKeyEvent: Sendable, Equatable {
    public var key: MacKeyEvent
    public var x, y: Double
    /// The tap's own re-post (its mark in `eventSourceUserData`).
    public var marked: Bool

    public init(key: MacKeyEvent, x: Double, y: Double, marked: Bool = false) {
        (self.key, self.x, self.y, self.marked) = (key, x, y, marked)
    }
}

/// What the tap's thread asks for each event, in O(1) under one lock: the snapshot the main
/// thread published, its lease, and the swallow-and-repost state. A marked event, a disarmed
/// gate or a stale lease passes, and leaves the state as it was.
public final class ChordTapGate: Sendable {
    private struct State {
        var snapshot = ChordTapSnapshot.disarmed
        var lease = ChordTapLease()
        var chords: ChordTapState

        /// Armed, with a fresh lease.
        func isLive(at now: Duration) -> Bool { snapshot.armed && lease.isFresh(at: now) }
    }

    private let state: Mutex<State>

    public init(table: [SystemChord] = SystemChord.taken) {
        state = Mutex(State(chords: ChordTapState(table: table)))
    }

    /// The main thread's view. Armed renews the lease and keeps the chord state; disarmed ends
    /// the lease and resets the chord state. `commandHeld`: ⌘ is down now. Arming with it down
    /// (the tap, off while disarmed, didn't see it pressed, and it may hold the Mac's switcher
    /// open) keeps chords the Mac's until ⌘ is up.
    public func publish(_ snapshot: ChordTapSnapshot, at now: Duration, commandHeld: Bool = false) {
        state.withLock {
            let arming = snapshot.armed && !$0.snapshot.armed
            $0.snapshot = snapshot
            if snapshot.armed {
                $0.lease.renew(at: now)
                if arming, commandHeld { $0.chords.commandWentDownUnseen() }
            } else {
                $0.lease.end()
                $0.chords.reset()
            }
        }
    }

    public func decide(_ event: TapKeyEvent, at now: Duration) -> TapDecision {
        state.withLock {
            guard !event.marked else { return .pass }
            // Not live, every event passes, still seen: a chord passed goes to the Mac, and a
            // key let go is no longer held.
            guard $0.isLive(at: now) else {
                _ = $0.chords.take(event.key, taking: false)
                return .pass
            }
            return $0.chords.take(event.key, taking: $0.snapshot.takes(x: event.x, y: event.y))
        }
    }

    /// After macOS disabled the tap for a slow callback: enable it again (`enable`, run under
    /// the lock, so a disarm can't fall between) only while armed with a fresh lease, and then
    /// reset the chord state, as keys went by unseen meanwhile; with ⌘ down (`commandHeld`),
    /// chords stay the Mac's until it is up, as when arming. A Tab of the host's chord held
    /// across the gap then opens the Mac's switcher, which ⌘'s release closes; the other way,
    /// a switcher the Mac opened in the gap would never see ⌘'s release.
    @discardableResult
    public func reenables(
        at now: Duration, commandHeld: Bool = false, enabling enable: () -> Void = {}
    ) -> Bool {
        state.withLock {
            guard $0.isLive(at: now) else { return false }
            if commandHeld { $0.chords.commandWentDownUnseen() } else { $0.chords.reset() }
            enable()
            return true
        }
    }
}
