import CoreGraphics
import Foundation
import GliffInput
import Synchronization

/// The event tap that takes ⌘Tab and ⌘Space for the host: an active, head-inserted session tap
/// on key events, on a thread and run loop of its own, asking `ChordTapGate` for each event. A
/// taken event is swallowed and a copy, marked as the tap's own, is posted to Glifftop alone,
/// where the window's key monitor handles it as any other. Made when the tap arms and
/// invalidated when it disarms (`ChordTapPresence`), so none exists while disarmed.
nonisolated final class SystemShortcutsTap: Sendable {
    /// The mark on a re-post (`eventSourceUserData`): "GFTP".
    static let marker: Int64 = 0x4746_5450

    /// Either ⌘ is down now, whether or not the tap saw it go down; any thread.
    static func commandIsDown() -> Bool {
        CGEventSource.flagsState(.combinedSessionState).contains(.maskCommand)
    }

    /// The tap's own re-post: it carries the mark.
    static func isRepost(_ event: CGEvent) -> Bool {
        event.getIntegerValueField(.eventSourceUserData) == marker
    }

    private let handler: TapHandler

    /// nil when macOS refuses the tap: no Accessibility.
    init?(gate: ChordTapGate, origin: ContinuousClock.Instant) {
        let mask: CGEventMask =
            (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
            | (1 << CGEventType.flagsChanged.rawValue)
        let handler = TapHandler(gate: gate, origin: origin)
        // `userInfo` is unretained: the thread keeps the handler alive while its run loop runs,
        // the only time the callback is called.
        guard
            let port = CGEvent.tapCreate(
                tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                eventsOfInterest: mask,
                callback: { _, type, event, info in
                    guard let info else { return Unmanaged.passUnretained(event) }
                    return Unmanaged<TapHandler>.fromOpaque(info).takeUnretainedValue().handle(type, event)
                }, userInfo: Unmanaged.passUnretained(handler).toOpaque())
        else { return nil }
        // Enabled by its thread once that services it, so no key waits on it before.
        CGEvent.tapEnable(tap: port, enable: false)
        handler.port = port
        self.handler = handler
        // The handler is set before the thread starts, which orders its writes before the
        // thread's reads.
        let thread = Thread {
            let runs = handler.runLoop.withLock { slot in
                // Not once `invalidate` came first.
                guard !slot.ended, let port = handler.port,
                    let source = CFMachPortCreateRunLoopSource(nil, port, 0)
                else { return false }
                slot.loop = CFRunLoopGetCurrent()
                CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
                CGEvent.tapEnable(tap: port, enable: true)
                return true
            }
            // Returns once `invalidate` took the port's source away and woke it.
            if runs { CFRunLoopRun() }
            withExtendedLifetime(handler) {}
        }
        thread.name = "Glifftop shortcuts tap"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    func setEnabled(_ on: Bool) {
        if let port = handler.port { CGEvent.tapEnable(tap: port, enable: on) }
    }

    var isEnabled: Bool {
        handler.port.map { CGEvent.tapIsEnabled(tap: $0) } ?? false
    }

    /// Disabled for good: the port invalidated, and its thread's run loop, left with no source,
    /// woken so that it ends (invalidating alone leaves it waiting).
    func invalidate() {
        guard let port = handler.port else { return }
        CGEvent.tapEnable(tap: port, enable: false)
        handler.runLoop.withLock { slot in
            slot.ended = true
            CFMachPortInvalidate(port)
            if let loop = slot.loop { CFRunLoopWakeUp(loop) }
        }
    }

    /// How often macOS disabled the tap for a slow callback, and how many of its own re-posts
    /// it saw again.
    var counts: (timeouts: Int, marked: Int) {
        (handler.timeouts.load(ordering: .relaxed), handler.marked.load(ordering: .relaxed))
    }
}

/// The callback's side: the gate, the clock's origin and the port, each set before the tap's
/// thread starts and never changed after.
private nonisolated final class TapHandler: @unchecked Sendable {
    let gate: ChordTapGate
    let origin: ContinuousClock.Instant
    var port: CFMachPort?
    /// The tap thread's run loop once it has the port's source, and whether `invalidate` came.
    let runLoop = Mutex(RunLoopSlot())
    let timeouts = Atomic(0)
    let marked = Atomic(0)

    init(gate: ChordTapGate, origin: ContinuousClock.Instant) {
        (self.gate, self.origin) = (gate, origin)
    }

    /// O(1): the gate's answer, then the event passed on, or swallowed and re-posted.
    func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        let now = ContinuousClock.now - origin
        if type == .tapDisabledByTimeout {
            timeouts.add(1, ordering: .relaxed)
            if let port {
                gate.reenables(at: now, commandHeld: SystemShortcutsTap.commandIsDown()) {
                    CGEvent.tapEnable(tap: port, enable: true)
                }
            }
        }
        // `.tapDisabledByUserInput` (the tap's own disable posts it) and anything else pass
        // untouched.
        guard let key = MacKeyEvent(event, type: type) else { return Unmanaged.passUnretained(event) }
        let isMarked = SystemShortcutsTap.isRepost(event)
        if isMarked { marked.add(1, ordering: .relaxed) }
        let location = event.location
        let decision = gate.decide(
            TapKeyEvent(key: key, x: location.x, y: location.y, marked: isMarked), at: now)
        guard decision == .repost else { return Unmanaged.passUnretained(event) }
        if let copy = event.copy() {
            copy.setIntegerValueField(.eventSourceUserData, value: SystemShortcutsTap.marker)
            copy.postToPid(getpid())
        }
        return nil
    }
}

private nonisolated struct RunLoopSlot {
    var loop: CFRunLoop?
    var ended = false
}
