import GliffClipboard
import GliffMachines
import GliffMacros
import GliffSession
import GliffTransport
import GliffVideo

/// A new session's construction, its macros' start and its input's attach, for `start`.
extension SessionModel {
    /// A connect to `destination` showing `screen`, told to the window's macros: the gate its
    /// transport waits at, nil with no macros. `fresh`: the person's own attempt, whose
    /// `before` macros may ask for a sign-in.
    func macroStart(
        destination: SSHTarget, screen: ScreenChoice, kind: MacroConnectKind, fresh: Bool
    ) -> BeforeGate? {
        macros.connecting(
            kind, machine: machines.list.machine(for: destination.value), destination: destination,
            screen: screen, access: MacroAccess(fresh: fresh, asker: signIn.queue))
    }

    /// The session to `destination` showing `screen`, publishing into this start's slots, after
    /// its `before` macros. `fresh`: the person's own attempt, which asks for a sign-in again.
    func makeSession(
        to destination: SSHTarget, screen: ScreenChoice, fresh: Bool, before: BeforeGate?,
        decoder: VideoToolboxDecoder
    ) -> Session {
        let pixels = DisplayMetrics.largestDisplayPixels()
        // Hello carries no keymap: one the server's xkeyboard-config can't compile would fail
        // its setup, where a Keymap that fails is ignored (it keeps US). The Mac's layout
        // goes as a Keymap straight after, queued before the session runs.
        return Session(
            transport: AppConnections.session(
                on: destination, serverArguments: screen.serverArguments, fresh: fresh, asker: signIn.queue,
                before: before),
            configuration: SessionConfiguration(maxWidth: pixels.width, maxHeight: pixels.height),
            decoder: decoder, features: [LockStateFeature(capsLock: KeyboardLocks.capsLock)], cursor: cursor,
            pointer: remotePointer,
            clipboard: ClipboardSetup(source: PasteboardSource()), observer: protocolObserver,
            barrier: AppConnections.inputBarrier)
    }

    /// The window's keys, pointer and clipboard to `session`, whose host is `host`.
    func attachInput(to session: Session) {
        capture.attach(
            target: { [weak self] in self?.activationTarget(macPointer: $0) }, send: { session.send($0) },
            activate: { session.activate($0) }, pointer: remotePointer)
        clipboard.attach(session, host: host)
    }
}
