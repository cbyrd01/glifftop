import GliffTestSupport
import GliffTransport
import Testing

@testable import GliffPorts

/// A host with a shared connection (the tabs') and a separate one (forwards'), each opened by
/// its own `PortsOpener` and timed by its own clock, under one `BulkRoute`.
struct SeparateBench {
    let clock = ManualClock()
    let sharedClock = ManualClock()
    let separateClock = ManualClock()
    let sharedOpener = PortsOpener()
    let separateOpener = PortsOpener()
    let mac = PortsMac()
    let shared: HostConnections
    let separate: HostConnections
    let route: BulkRoute
    let registry: PortsRegistry

    /// `sharedLimit` 1 leaves the watcher no spare place: forwards only.
    init(sharedLimit: Int = 1) {
        shared = HostConnections(open: sharedOpener.open, clock: sharedClock, leaseLimit: sharedLimit)
        separate = HostConnections(open: separateOpener.open, clock: separateClock)
        route = BulkRoute(shared: shared, separate: separate)
        registry = PortsRegistry(route: route, clock: clock, check: mac.check, pick: mac.pick)
    }

    func omarchy() throws -> SSHTarget { try SSHTarget("omarchy") }

    static func forward(_ local: Int, remote: Int? = nil) -> PortForward {
        PortForward(localPort: local, destination: .localhost, remotePort: remote ?? local)!
    }

    static func both(_ port: Int) -> [PortsCall] { [.forward(port, .ipv4), .forward(port, .ipv6)] }
    static func cancels(_ port: Int) -> [PortsCall] { [.cancel(port, .ipv4), .cancel(port, .ipv6)] }

    static func configured(_ port: Int) -> ConfiguredForwards {
        ConfiguredForwards(local: [ConfiguredForward(forward: forward(port), bind: nil)], notApplied: [])
    }

    /// A tab's lease on the shared connection.
    func tab() async throws -> HostLease { try await shared.lease(for: omarchy()) }

    func hold(saved: [PortForward] = []) async throws -> PortsHold {
        await registry.hold(try omarchy(), saved: saved)
    }

    func ports() async throws -> HostPorts { try #require(await registry.ports(for: omarchy())) }

    func state(of remote: Int) async throws -> ForwardState? {
        try await ports().snapshot.forwarded.first { $0.remotePort == remote }?.state
    }

    /// Whether the forward of `remote` becomes `state` within the poll's time.
    func becomes(_ remote: Int, _ state: ForwardState?) async -> Bool {
        await eventually { (try? await self.state(of: remote)) == state }
    }

    /// The calls on the shared and separate connections numbered `index`; none for one not made.
    func sharedCalls(_ index: Int = 0) -> [PortsCall] {
        sharedOpener.made.dropFirst(index).first?.calls ?? []
    }
    func separateCalls(_ index: Int = 0) -> [PortsCall] {
        separateOpener.made.dropFirst(index).first?.calls ?? []
    }

    func mayOpenSeparate() throws -> Bool { route.mayOpenSeparate(for: try omarchy()) }
}
