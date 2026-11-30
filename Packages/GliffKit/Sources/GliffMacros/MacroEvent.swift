public import Foundation
public import GliffTransport

/// How a connect came about (spec 3.1). A person's connect and Try Again start a connection; a
/// reconnect's try, a View ▸ Screen switch and a restart in place stay in it.
public enum MacroConnectKind: Equatable, Sendable {
    case person
    case tryAgain
    case reconnectTry
    case screenSwitch
    /// The same connect started again in place on another screen (a Focused Monitor mirror
    /// whose monitor is gone): its `before` macros, already run, don't run again.
    case restart

    /// Whether this starts a connection, and so may ask about macros.
    public var startsConnection: Bool { self == .person || self == .tryAgain }

    /// View ▸ Screen's start: a switch of a live session or of one reconnecting, or, once the
    /// session has ended for good, a start of the connection again, as Try Again's.
    public static func screenSwitch(sessionEnded: Bool, reconnecting: Bool) -> MacroConnectKind {
        sessionEnded && !reconnecting ? .tryAgain : .screenSwitch
    }
}

/// The person's answer to a macro's question. Always Run is `.run`, its approval stored by the
/// caller (`MachineList.approve`).
public enum MacroAnswer: Equatable, Sendable {
    case run
    case dontRun
}

/// One run to make.
public struct MacroRequest: Sendable {
    public let runID: UUID
    public let macro: Macro
    public let context: MacroContext
    public let access: MacroAccess
}

/// One moment's runs, made one at a time in order (`MacroSequence`) and cancelled as a whole.
public struct MacroBatch: Identifiable, Sendable {
    public let id: UUID
    public let requests: [MacroRequest]
}

/// What happened to the window, for `MacroSession`. Each moment's event carries the machine's
/// macros as stored now.
public enum MacroEvent: Sendable {
    /// A connect, with the screen chosen and the access its `before` macros have.
    case connect(MacroConnectKind, list: [Macro], screen: ScreenChoice, access: MacroAccess)
    /// The session reached HelloAck: its output's name, and whether that is a virtual screen.
    case reachedHelloAck(list: [Macro], output: String, headless: Bool)
    case interrupted(Bool)
    /// The link is known lost: the session ended, or a reconnect began.
    case linkLost
    /// Disconnect, closing the tab or window, or quitting: the same rules hold for each.
    case end(list: [Macro])
    /// Connection ▸ Run Macro.
    case runMacro(id: UUID, list: [Macro])
    case answered(id: UUID, MacroAnswer)
    case finished(runID: UUID, MacroRun)
    /// The time has moved on; `now` comes with every event.
    case tick
    /// Settings ▸ Run macros automatically.
    case automaticRuns(Bool)
}

/// The `before` macro whose failure stopped the session, and how it ended, for the window.
public struct MacroFailure: Equatable, Sendable {
    public let name: String
    public let result: MacroResult
}

/// What the caller does for `MacroSession`.
public enum MacroAction: Sendable {
    /// Ask about these macros, one sheet each, before the host is reached.
    case ask([Macro])
    /// Close the questions still open: their answer is Don't Run.
    case closeQuestions
    case run(MacroBatch)
    /// Cancel these batches: the run going on ends "Stopped", and the rest don't start.
    case cancel([UUID])
    /// The `before` macros are done: the session may start.
    case startSession
    /// End the session `.connectFailed(.macroFailed)`: this macro failed.
    case stopSession(MacroFailure)
    /// A `before` run couldn't sign in: end the session's connect with this failure, as its own
    /// sign-in would have.
    case failStart(TransportError)
    case log(MacroLogEntry)
    /// Send the departing session's Bye: its `disconnect` batch is done or out of time. Nil is
    /// the window's session as it ends with no `disconnect` batch to wait for.
    case endDepartingSession(UUID?)
    /// Send `.tick` at this time.
    case deadline(ContinuousClock.Instant)
}
