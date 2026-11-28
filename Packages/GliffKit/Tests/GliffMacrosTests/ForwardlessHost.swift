import GliffTransport

/// A test host that carries channels only: a macro never forwards a port.
protocol ForwardlessHost: HostConnection {}

extension ForwardlessHost {
    func forward(_ forward: PortForward, on loopback: Loopback) async throws(ForwardError) {
        throw .failed
    }

    func cancel(_ forward: PortForward, on loopback: Loopback) async throws(ForwardError) {}

    var configuredForwards: ConfiguredForwards { get async { .none } }
}
