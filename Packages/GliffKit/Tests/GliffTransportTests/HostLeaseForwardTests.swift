import Testing

@testable import GliffTransport

/// A lease forwards and cancels on the connection it holds, as a passive lease does.
@Suite struct HostLeaseForwardTests {
    let opener = FakeOpener()
    let hosts: HostConnections

    init() { hosts = HostConnections(open: opener.open) }

    static let web = PortForward(localPort: 5173, destination: .localhost, remotePort: 5173)!

    @Test func aLeaseForwardsOnItsConnection() async throws {
        let lease: any ForwardingLease = try await hosts.lease(for: SSHTarget("omarchy"))
        try await lease.forward(Self.web, on: .ipv4)
        try await lease.cancel(Self.web, on: .ipv4)
        #expect(opener.made.first?.forwardCalls == [.forward(Self.web, .ipv4), .cancel(Self.web, .ipv4)])
    }

    @Test func anEndedLeaseForwardsNothing() async throws {
        let lease = try await hosts.lease(for: SSHTarget("omarchy"))
        await lease.end()
        await #expect(throws: ForwardError.connectionLost) { try await lease.forward(Self.web, on: .ipv4) }
        await #expect(throws: ForwardError.connectionLost) { try await lease.cancel(Self.web, on: .ipv4) }
        #expect(opener.made.first?.forwardCalls == [])
    }

    @Test func itsConnectionIDIsTheEventsOne() async throws {
        let events = try await hosts.events(for: SSHTarget("omarchy"))
        let lease = try await hosts.lease(for: SSHTarget("omarchy"))
        var opened: Int?
        for await event in events {
            if case .opened(let id) = event {
                opened = id
                break
            }
        }
        #expect(opened == lease.connectionID)
    }

    @Test func aLeaseOnALostConnectionForwardsNothing() async throws {
        let target = try SSHTarget("omarchy")
        let lease = try await hosts.lease(for: target)
        try #require(opener.made.first).lose(.unreachable)
        #expect(await eventually { await hosts.connectionCount(for: target) == 0 })
        await #expect(throws: ForwardError.connectionLost) { try await lease.forward(Self.web, on: .ipv4) }
        #expect(opener.made.first?.forwardCalls == [])
    }
}
