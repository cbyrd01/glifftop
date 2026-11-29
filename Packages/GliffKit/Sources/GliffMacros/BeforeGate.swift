public import GliffTransport
import Synchronization

/// Where one connect's `before` macros stand, for its `BeforeSessionTransport`: settled once by
/// the window (the session may start, the macros stopped it, or a sign-in failed, as
/// `MacroAction.startResult` says), and waited for by the connect, which a cancel ends at once.
/// It holds values only, never a window.
public final class BeforeGate: Sendable {
    private typealias Outcome = Result<Void, TransportError>

    private let state = Mutex<(outcome: Outcome?, waiters: [CheckedContinuation<Outcome, Never>])>((nil, []))

    public init() {}

    /// The first outcome holds; later ones are ignored.
    public func settle(_ outcome: Result<Void, TransportError>) {
        let waiters = state.withLock { state -> [CheckedContinuation<Outcome, Never>] in
            guard state.outcome == nil else { return [] }
            state.outcome = outcome
            defer { state.waiters = [] }
            return state.waiters
        }
        for waiter in waiters { waiter.resume(returning: outcome) }
    }

    /// Returns once the gate is settled to start; throws its failure, or `.cancelled` once the
    /// connect is cancelled. Every wait returns at the settle.
    public func wait() async throws(TransportError) {
        let outcome = await withTaskCancellationHandler {
            await withCheckedContinuation { (waiter: CheckedContinuation<Outcome, Never>) in
                let settled = state.withLock { state -> Outcome? in
                    if let outcome = state.outcome { return outcome }
                    state.waiters.append(waiter)
                    return nil
                }
                if let settled { waiter.resume(returning: settled) }
            }
        } onCancel: {
            settle(.failure(.cancelled))
        }
        try outcome.get()
    }
}
