import Synchronization

/// Which of a host's connections carries a port forward: the shared one the sessions use, or
/// the separate one for forwards and files (`BulkRoute`).
public enum ConnectionKind: Hashable, Sendable {
    case shared
    case separate
}

/// Where a host's port forwards and file transfers run: on a separate connection of their own
/// (`separate`), so their traffic doesn't queue behind or ahead of the sessions', or on the
/// sessions' shared one.
///
/// - `usesSeparate` is the person's setting; it is always false without `separate`.
/// - The separate connection never asks a question. A host whose separate open failed (any way
///   but a cancel) is "shared only" until `connected(_:)`, a connect the person starts, so a
///   host that needs a password doesn't try a doomed open for every forward or copy. A failure
///   of an open begun before that connect (`connectMark(for:)`) is no longer news.
/// - Observers hear each change of `usesSeparate`, outside the lock; none for an unchanged set.
public final class BulkRoute: Sendable {
    public let shared: HostConnections
    public let separate: HostConnections?

    private struct State {
        var usesSeparate: Bool
        /// Destinations, as typed, whose separate open failed.
        var sharedOnly: Set<String> = []
        /// How many connects the person started, by destination.
        var connects: [String: Int] = [:]
        var observers: [@Sendable () -> Void] = []
    }
    private let state: Mutex<State>

    public init(shared: HostConnections, separate: HostConnections? = nil, usesSeparate: Bool = true) {
        (self.shared, self.separate) = (shared, separate)
        state = Mutex(State(usesSeparate: usesSeparate && separate != nil))
    }

    public var usesSeparate: Bool { state.withLock { $0.usesSeparate } }

    public func setUsesSeparate(_ uses: Bool) {
        let new = uses && separate != nil
        let observers = state.withLock { state -> [@Sendable () -> Void] in
            guard new != state.usesSeparate else { return [] }
            state.usesSeparate = new
            return state.observers
        }
        for observer in observers { observer() }
    }

    /// Whether a forward or a transfer to `target` may open (or use) the separate connection.
    public func mayOpenSeparate(for target: SSHTarget) -> Bool {
        state.withLock { $0.usesSeparate && !$0.sharedOnly.contains(target.value) }
    }

    /// Where `target`'s connects stand, taken as a separate open begins.
    public func connectMark(for target: SSHTarget) -> Int {
        state.withLock { $0.connects[target.value, default: 0] }
    }

    /// `target`'s separate connection didn't open: it is shared only until its next connect.
    /// `mark` is `connectMark(for:)` when the open began; a connect since makes it stale.
    public func separateFailed(for target: SSHTarget, mark: Int? = nil) {
        state.withLock { state in
            guard mark.map({ $0 == state.connects[target.value, default: 0] }) ?? true else { return }
            state.sharedOnly.insert(target.value)
        }
    }

    /// The person started a connect to `target`: its separate connection may be tried again.
    public func connected(_ target: SSHTarget) {
        state.withLock { state in
            state.sharedOnly.remove(target.value)
            state.connects[target.value, default: 0] += 1
        }
    }

    /// Calls `changed` after each change of `usesSeparate`, for the route's life.
    public func observe(_ changed: @escaping @Sendable () -> Void) {
        state.withLock { $0.observers.append(changed) }
    }
}
