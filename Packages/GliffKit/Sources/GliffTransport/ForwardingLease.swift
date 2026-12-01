/// A hold on a host's connection that port forwards are asked of: a `PassiveLease` (the shared
/// connection, as the port watcher follows it) or a `HostLease` (the separate connection, which
/// it keeps open). Once it or its connection has ended, `forward` and `cancel` fail as
/// `.connectionLost`.
public protocol ForwardingLease: AnyObject, Sendable {
    /// The number of the connection it is on, as `ConnectionEvent`s give it.
    var connectionID: Int { get }
    func forward(_ forward: PortForward, on loopback: Loopback) async throws(ForwardError)
    func cancel(_ forward: PortForward, on loopback: Loopback) async throws(ForwardError)
}

extension PassiveLease: ForwardingLease {}

extension HostLease: ForwardingLease {
    public var connectionID: Int { current.id }

    public func forward(_ forward: PortForward, on loopback: Loopback) async throws(ForwardError) {
        try await liveForwarding().forward(forward, on: loopback)
    }

    public func cancel(_ forward: PortForward, on loopback: Loopback) async throws(ForwardError) {
        try await liveForwarding().cancel(forward, on: loopback)
    }

    /// Whether the lease still holds its connection and its owner still counts it live: false,
    /// its end has been announced, or will never be.
    public var isLive: Bool {
        get async { await liveForwardingConnection() != nil }
    }

    /// Whether its owner's `closeAll()` has come since it was taken.
    public var wasClosed: Bool {
        get async { await owner.generation != generation }
    }

    private func liveForwarding() async throws(ForwardError) -> any HostConnection {
        guard let connection = await liveForwardingConnection() else { throw .connectionLost }
        return connection
    }

    private func liveForwardingConnection() async -> (any HostConnection)? {
        guard let (id, connection) = liveConnection, await owner.liveIndex(key, id) != nil else { return nil }
        return connection
    }
}
