import CoreGraphics

/// The Mac keyboard's lock keys, for the host's (`LockStateFeature`).
enum KeyboardLocks {
    /// Whether Caps Lock is on now, as the whole login session sees it. Safe on any thread.
    nonisolated static func capsLock() -> Bool {
        CGEventSource.flagsState(.combinedSessionState).contains(.maskAlphaShift)
    }
}
