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
/// - The separate connection shows no question (no asker, so batch mode; an agent may still ask
///   in its own window). A host whose separate open failed (any way
///   but a cancel) is "shared only" until a connect the person starts (`connected(_:fresh:)`),
///   so a host that needs a password doesn't try a doomed open for every forward or copy. A
///   network failure (`isNetwork(_:)`) lasts only until the host's next session start, an
///   automatic reconnect's included. A failure of an open begun before a session start
///   (`connectMark(for:)`) is no longer news.
/// - Observers hear each change of `usesSeparate`, outside the lock; none for an unchanged set.
public final class BulkRoute: Sendable {
    public let shared: HostConnections
    public let separate: HostConnections?

    private struct State {
        var usesSeparate: Bool
        /// Destinations, as typed, whose separate open failed, each with whether the failure was
        /// the network's.
        var sharedOnly: [String: Bool] = [:]
        /// How many sessions started, by destination.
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
        state.withLock { $0.usesSeparate && $0.sharedOnly[target.value] == nil }
    }

    /// Where `target`'s connects stand, taken as a separate open begins.
    public func connectMark(for target: SSHTarget) -> Int {
        state.withLock { $0.connects[target.value, default: 0] }
    }

    /// `target`'s separate connection didn't open: it is shared only until the person's next
    /// connect, or with `network`, until its next session start. `mark` is `connectMark(for:)`
    /// when the open began; a session start since makes it stale.
    public func separateFailed(for target: SSHTarget, mark: Int? = nil, network: Bool = false) {
        state.withLock { state in
            guard mark.map({ $0 == state.connects[target.value, default: 0] }) ?? true else { return }
            state.sharedOnly[target.value] = network && state.sharedOnly[target.value] != false
        }
    }

    /// A session to `target` started: its separate connection may be tried again after a
    /// network failure, and after any failure when the person started it (`fresh`).
    public func connected(_ target: SSHTarget, fresh: Bool = true) {
        state.withLock { state in
            if fresh || state.sharedOnly[target.value] == true { state.sharedOnly[target.value] = nil }
            state.connects[target.value, default: 0] += 1
        }
    }

    /// Whether `error` is the network's answer (the host not found or not reached, the
    /// connection lost under a channel's open, or ssh's own words for anything else, such as a
    /// reset), not the host's to this sign-in.
    public static func isNetwork(_ error: TransportError) -> Bool {
        switch error {
        case .exited(_, .hostNotFound), .exited(_, .localNameNotFound), .exited(_, .connectionRefused),
            .exited(_, .unreachable), .exited(_, .noRoute), .exited(_, .sharedConnectionLost),
            .exited(_, .other):
            true
        default:
            false
        }
    }

    /// Calls `changed` after each change of `usesSeparate`, for the route's life: an observer is
    /// never removed, so one that holds its owner weakly (as the registries do) hears changes only
    /// while that owner is kept.
    public func observe(_ changed: @escaping @Sendable () -> Void) {
        state.withLock { $0.observers.append(changed) }
    }
}
