import GliffTransport
import Testing

/// A test host that carries command channels only: a macro never forwards a port or asks for
/// a subsystem.
protocol ForwardlessHost: HostConnection {}

extension ForwardlessHost {
    func forward(_ forward: PortForward, on loopback: Loopback) async throws(ForwardError) {
        throw .failed
    }

    func cancel(_ forward: PortForward, on loopback: Loopback) async throws(ForwardError) {}

    var configuredForwards: ConfiguredForwards { get async { .none } }

    /// A subsystem asked for is an issue, and fails as cancelled.
    func channel(subsystem name: String) async throws(TransportError) -> any ByteConnection {
        Issue.record("a macro asked for a subsystem")
        throw .cancelled
    }
}
