import Synchronization
import Testing

@testable import GliffTransport

/// The choice of connection for port forwards and files, and each host's "shared only" memory.
@Suite struct BulkRouteTests {
    let shared = HostConnections(open: FakeOpener().open)
    let separate = HostConnections(open: FakeOpener().open)

    func omarchy() throws -> SSHTarget { try SSHTarget("omarchy") }
    func other() throws -> SSHTarget { try SSHTarget("other") }

    @Test func itIsOnByDefault() throws {
        let route = BulkRoute(shared: shared, separate: separate)
        #expect(route.usesSeparate)
        #expect(try route.mayOpenSeparate(for: omarchy()))
    }

    @Test func withoutSeparateConnectionsItIsOff() throws {
        let route = BulkRoute(shared: shared)
        route.setUsesSeparate(true)
        #expect(route.usesSeparate == false)
        #expect(try route.mayOpenSeparate(for: omarchy()) == false)
    }

    @Test func aFailureIsRememberedPerHost() throws {
        let route = BulkRoute(shared: shared, separate: separate)
        try route.separateFailed(for: omarchy())
        #expect(try route.mayOpenSeparate(for: omarchy()) == false)
        #expect(try route.mayOpenSeparate(for: other()))
    }

    @Test func aConnectForgetsTheFailure() throws {
        let route = BulkRoute(shared: shared, separate: separate)
        try route.separateFailed(for: omarchy())
        try route.connected(other())
        #expect(try route.mayOpenSeparate(for: omarchy()) == false)
        try route.connected(omarchy())
        #expect(try route.mayOpenSeparate(for: omarchy()))
    }

    /// A network failure lasts until the host's next session start, a reconnect's included; a
    /// sign-in's until a connect the person starts.
    @Test func aNetworkFailureEndsAtAReconnect() throws {
        let route = BulkRoute(shared: shared, separate: separate)
        try route.separateFailed(for: omarchy(), network: true)
        try route.separateFailed(for: other())
        try route.connected(omarchy(), fresh: false)
        try route.connected(other(), fresh: false)
        #expect(try route.mayOpenSeparate(for: omarchy()))
        #expect(try route.mayOpenSeparate(for: other()) == false)
        try route.connected(other())
        #expect(try route.mayOpenSeparate(for: other()))
    }

    @Test func networkFailuresAreTheNetworksAnswers() {
        for failure in [
            ConnectFailure.hostNotFound, .localNameNotFound, .connectionRefused, .unreachable, .noRoute,
            .sharedConnectionLost, .other("Connection reset by peer"),
        ] {
            #expect(BulkRoute.isNetwork(.exited(status: 255, failure: failure)))
        }
        for failure in [ConnectFailure.permissionDenied, .agentRefused, .signInTimedOut, .unknownHostKey] {
            #expect(BulkRoute.isNetwork(.exited(status: 255, failure: failure)) == false)
        }
        #expect(BulkRoute.isNetwork(.launchFailed("ssh")) == false)
    }

    @Test func offMeansNoSeparateOpen() throws {
        let route = BulkRoute(shared: shared, separate: separate)
        route.setUsesSeparate(false)
        #expect(route.usesSeparate == false)
        #expect(try route.mayOpenSeparate(for: omarchy()) == false)
    }

    @Test func itStartsAsTold() {
        #expect(BulkRoute(shared: shared, separate: separate, usesSeparate: false).usesSeparate == false)
    }

    @Test func observersHearAChangeOnce() {
        let route = BulkRoute(shared: shared, separate: separate)
        let heard = Mutex(0)
        route.observe { heard.withLock { $0 += 1 } }
        route.setUsesSeparate(false)
        #expect(heard.withLock { $0 } == 1)
        route.setUsesSeparate(false)
        #expect(heard.withLock { $0 } == 1)
        route.setUsesSeparate(true)
        #expect(heard.withLock { $0 } == 2)
    }
}
