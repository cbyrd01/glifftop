public import GliffTransport

/// A session's transport with its `before` macros first (spec 3.2): `connect()` awaits
/// `prepare`, then connects `inner`, so `gliff-server` starts only once they are done.
/// `prepare` runs in the connect's own task, and must return or throw once that task is
/// cancelled (a Disconnect) or its batch is: `inner` is then never connected. It throws
/// `macroFailed` when a macro stops the session; the session then ends
/// `.connectFailed(.macroFailed)`.
public struct BeforeSessionTransport: Transport {
    /// What `prepare` throws when a "Stop the session if this fails" macro failed.
    public static let macroFailed = TransportError.exited(status: 1, failure: .macroFailed)

    private let inner: any Transport
    private let prepare: @Sendable () async throws(TransportError) -> Void

    public init(inner: any Transport, prepare: @escaping @Sendable () async throws(TransportError) -> Void) {
        (self.inner, self.prepare) = (inner, prepare)
    }

    public func connect() async throws(TransportError) -> any ByteConnection {
        try await prepare()
        if Task.isCancelled { throw .cancelled }
        return try await inner.connect()
    }
}

extension MacroAction {
    /// What this action means for the session's connect when it ends a `before` batch: start
    /// (`prepare` returns), or the failure `prepare` throws. Nil for any other action.
    public var startResult: Result<Void, TransportError>? {
        switch self {
        case .startSession: .success(())
        case .stopSession: .failure(BeforeSessionTransport.macroFailed)
        case .failStart(let error): .failure(error)
        case .ask, .closeQuestions, .run, .cancel, .log, .endDepartingSession, .deadline: nil
        }
    }
}
