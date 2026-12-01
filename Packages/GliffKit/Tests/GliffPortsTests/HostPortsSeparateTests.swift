import GliffTestSupport
import GliffTransport
import Testing

@testable import GliffPorts

/// Forwards go to the host's separate connection, opened on first need, and fall back to the
/// shared one when it doesn't open.
@Suite struct HostPortsSeparateTests {
    let bench = SeparateBench()
    typealias Bench = SeparateBench

    @Test func forwardsGoToTheSeparateConnection() async throws {
        let tab = try await bench.tab()
        let hold = try await bench.hold(saved: [Bench.forward(5173)])
        #expect(await bench.becomes(5173, .active(local: 5173, loopbacks: .both)))
        #expect(bench.separateCalls() == Bench.both(5173))
        #expect(bench.sharedCalls() == [])
        await hold.end()
        await tab.end()
    }

    @Test func configForwardsGoThereToo() async throws {
        bench.sharedOpener.configure(Bench.configured(8080))
        let tab = try await bench.tab()
        let hold = try await bench.hold()
        #expect(await bench.becomes(8080, .active(local: 8080, loopbacks: .both)))
        #expect(bench.separateCalls() == Bench.both(8080))
        #expect(bench.sharedCalls() == [])
        await hold.end()
        await tab.end()
    }

    @Test func offTheyStayShared() async throws {
        bench.route.setUsesSeparate(false)
        let tab = try await bench.tab()
        let hold = try await bench.hold(saved: [Bench.forward(5173)])
        #expect(await bench.becomes(5173, .active(local: 5173, loopbacks: .both)))
        #expect(bench.sharedCalls() == Bench.both(5173))
        #expect(bench.separateOpener.made.isEmpty)
        await hold.end()
        await tab.end()
    }

    @Test func itOpensOnFirstNeed() async throws {
        let tab = try await bench.tab()
        let hold = try await bench.hold()
        #expect(bench.separateOpener.opens == 0)
        try await bench.ports().forward(remote: 3000, destination: .localhost, localPort: nil)
        #expect(bench.separateOpener.opens == 1)
        #expect(bench.separateCalls() == Bench.both(3000))
        await hold.end()
        await tab.end()
    }

    @Test func theWatcherStaysShared() async throws {
        let bench = SeparateBench(sharedLimit: 2)
        let tab = try await bench.tab()
        let hold = try await bench.hold(saved: [Bench.forward(5173)])
        #expect(await eventually { (bench.sharedOpener.made.first?.channels.count ?? 0) == 1 })
        #expect(await bench.becomes(5173, .active(local: 5173, loopbacks: .both)))
        #expect(bench.separateOpener.made.allSatisfy { $0.channels.isEmpty })
        await hold.end()
        await tab.end()
    }

    @Test(arguments: [
        TransportError.exited(status: 255, failure: .permissionDenied),
        .exited(status: 255, failure: .unreachable), .exited(status: 255, failure: .signInTimedOut),
        .launchFailed("no ssh"),
    ])
    func aFailedOpenFallsBackToShared(_ error: TransportError) async throws {
        bench.separateOpener.failNext(error)
        let tab = try await bench.tab()
        let hold = try await bench.hold(saved: [Bench.forward(5173)])
        #expect(await bench.becomes(5173, .active(local: 5173, loopbacks: .both)))
        #expect(bench.sharedCalls() == Bench.both(5173))
        #expect(try bench.mayOpenSeparate() == false)
        await hold.end()
        await tab.end()
    }

    /// A failure that asked nothing: `HostConnections` remembers a refused sign-in for 10 s of
    /// its own, whatever the route says.
    @Test func theFallbackIsRememberedUntilTheNextConnect() async throws {
        bench.separateOpener.failNext(.exited(status: 255, failure: .unreachable))
        let tab = try await bench.tab()
        let hold = try await bench.hold()
        let ports = try await bench.ports()
        await ports.forward(remote: 3000, destination: .localhost, localPort: nil)
        #expect(bench.sharedCalls() == Bench.both(3000))
        #expect(bench.separateOpener.opens == 1)
        bench.route.connected(try bench.omarchy())
        await ports.forward(remote: 4000, destination: .localhost, localPort: nil)
        #expect(bench.separateOpener.opens == 2)
        #expect(bench.separateCalls() == Bench.both(4000))
        await hold.end()
        await tab.end()
    }

    @Test func aCancelledOpenIsNotRemembered() async throws {
        bench.separateOpener.hold()
        let tab = try await bench.tab()
        let hold = try await bench.hold()
        let ports = try await bench.ports()
        let forwarding = Task { await ports.forward(remote: 3000, destination: .localhost, localPort: nil) }
        #expect(await eventually { bench.separateOpener.waitingCount == 1 })
        let closing = Task { await bench.separate.closeAll() }
        #expect(await bench.becomes(3000, .waiting))
        bench.separateOpener.release()
        await closing.value
        _ = await forwarding.value
        #expect(try await bench.state(of: 3000) == .waiting)
        #expect(try bench.mayOpenSeparate())
        #expect(bench.sharedCalls() == [])
        await hold.end()
        await tab.end()
    }

    @Test func aLostSharedConnectionKeepsSeparateForwards() async throws {
        let tab = try await bench.tab()
        let hold = try await bench.hold(saved: [Bench.forward(5173)])
        #expect(await bench.becomes(5173, .active(local: 5173, loopbacks: .both)))
        bench.sharedOpener.made[0].lose()
        let ports = try await bench.ports()
        #expect(await eventually { await ports.lease == nil })
        #expect(try await bench.state(of: 5173) == .active(local: 5173, loopbacks: .both))
        #expect(bench.separateCalls() == Bench.both(5173))
        await hold.end()
        await tab.end()
    }

    @Test func aLostSeparateConnectionsForwardsComeBack() async throws {
        let tab = try await bench.tab()
        let hold = try await bench.hold(saved: [Bench.forward(5173)])
        #expect(await bench.becomes(5173, .active(local: 5173, loopbacks: .both)))
        bench.separateOpener.made[0].lose()
        #expect(await eventually { bench.separateCalls(1) == Bench.both(5173) })
        #expect(await bench.becomes(5173, .active(local: 5173, loopbacks: .both)))
        #expect(bench.sharedCalls() == [])
        await hold.end()
        await tab.end()
    }

    @Test func aLostSeparateThatWontReopenFallsBack() async throws {
        let tab = try await bench.tab()
        let hold = try await bench.hold(saved: [Bench.forward(5173)])
        #expect(await bench.becomes(5173, .active(local: 5173, loopbacks: .both)))
        bench.separateOpener.failNext(.exited(status: 255, failure: .unreachable))
        bench.separateOpener.made[0].lose()
        #expect(await eventually { bench.sharedCalls() == Bench.both(5173) })
        #expect(await bench.becomes(5173, .active(local: 5173, loopbacks: .both)))
        await hold.end()
        await tab.end()
    }

    @Test func stopCancelsOnTheForwardsOwnConnection() async throws {
        let tab = try await bench.tab()
        let hold = try await bench.hold(saved: [Bench.forward(5173)])
        let ports = try await bench.ports()
        let id = try #require(await ports.snapshot.forwarded.first?.id)
        await ports.stop(id)
        #expect(bench.separateCalls() == Bench.both(5173) + Bench.cancels(5173))
        #expect(bench.sharedCalls() == [])
        await hold.end()
        await tab.end()
    }

    @Test func theGraceCancelsOnEachConnectionAndLetsGo() async throws {
        bench.separateOpener.failNext(.exited(status: 255, failure: .unreachable))
        let tab = try await bench.tab()
        let hold = try await bench.hold(saved: [Bench.forward(5173)])
        bench.route.connected(try bench.omarchy())
        try await bench.ports().forward(remote: 3000, destination: .localhost, localPort: nil)
        #expect(bench.sharedCalls() == Bench.both(5173))
        #expect(bench.separateCalls() == Bench.both(3000))
        await hold.end()
        #expect(await bench.clock.waitForSleepers(1))
        bench.clock.advance(by: .seconds(10))
        #expect(await eventually { bench.separateCalls() == Bench.both(3000) + Bench.cancels(3000) })
        #expect(await eventually { bench.sharedCalls() == Bench.both(5173) + Bench.cancels(5173) })
        #expect(await bench.separateClock.waitForSleepers(1))
        bench.separateClock.advance(by: .seconds(10))
        #expect(await eventually { bench.separateOpener.made[0].isClosed })
        await tab.end()
    }

    @Test func theLastHoldEndingWhileItOpensLeavesNothing() async throws {
        bench.separateOpener.hold()
        let tab = try await bench.tab()
        let hold = try await bench.hold()
        let ports = try await bench.ports()
        let forwarding = Task { await ports.forward(remote: 3000, destination: .localhost, localPort: nil) }
        #expect(await eventually { bench.separateOpener.waitingCount == 1 })
        await hold.end()
        #expect(await bench.clock.waitForSleepers(1))
        bench.clock.advance(by: .seconds(10))
        bench.separateOpener.release()
        _ = await forwarding.value
        #expect(await bench.separateClock.waitForSleepers(1))
        bench.separateClock.advance(by: .seconds(10))
        #expect(await eventually { bench.separateOpener.made.first?.isClosed == true })
        #expect(bench.separateCalls() == [])
        #expect(try await bench.registry.ports(for: bench.omarchy()) == nil)
        await tab.end()
    }
}
