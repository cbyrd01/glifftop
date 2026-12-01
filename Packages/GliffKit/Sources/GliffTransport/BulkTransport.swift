import os

/// A channel for port forwards' or files' traffic (`BulkRoute`): on the separate connection
/// while the route allows it, else on the shared one.
///
/// - The separate side is tried first; on any failure the shared side is tried at once, and its
///   error is the answer. A separate failure marks the host shared only once the shared side
///   has opened (both failing is the network's answer, not the host's), and never when the
///   caller was cancelled (a window gone, or the app's `closeAll()`, is no verdict on the host).
/// - A changed host key on the separate side is logged as an error: the shared connection,
///   signed in against the known key, carries the traffic, and the person's next connect meets
///   the key.
/// - The separate side never asks a question; the shared side asks through the caller's
///   `asker`, as any channel on it does.
public struct BulkTransport: Transport {
    private let route: BulkRoute
    private let target: SSHTarget
    private let separate: (any Transport)?
    private let shared: any Transport
    private static let log = Logger(subsystem: "io.github.cbyrd01.Glifftop", category: "BulkTransport")

    public init(route: BulkRoute, target: SSHTarget, separate: (any Transport)?, shared: any Transport) {
        (self.route, self.target, self.separate, self.shared) = (route, target, separate, shared)
    }

    /// `request`'s channel: on the route's separate connection with no asker, else on its
    /// shared one with `asker`.
    public init(route: BulkRoute, target: SSHTarget, request: ChannelRequest, asker: (any SignInAsker)?) {
        self.init(
            route: route, target: target,
            separate: route.separate.map {
                ChannelTransport(connections: $0, target: target, request: request)
            },
            shared: ChannelTransport(
                connections: route.shared, target: target, request: request, asker: asker))
    }

    public func connect() async throws(TransportError) -> any ByteConnection {
        var failed: (error: TransportError, mark: Int)?
        if let separate, route.mayOpenSeparate(for: target) {
            let mark = route.connectMark(for: target)
            do {
                return try await separate.connect()
            } catch {
                if error == .cancelled || Task.isCancelled { throw .cancelled }
                failed = (error, mark)
            }
        }
        let connection = try await shared.connect()
        if let failed {
            route.separateFailed(for: target, mark: failed.mark, network: BulkRoute.isNetwork(failed.error))
            if case .exited(_, .changedHostKey) = failed.error {
                Self.log.error("separate connection met a changed host key: on the shared one")
            } else {
                Self.log.info("separate connection didn't open: on the shared one")
            }
        }
        return connection
    }
}
