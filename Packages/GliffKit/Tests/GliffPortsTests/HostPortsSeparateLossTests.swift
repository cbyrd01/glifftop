import GliffTestSupport
import GliffTransport
import Testing

@testable import GliffPorts

/// The separate connection's losses and races: a shared connection coming back, a separate one
/// lost without its end announced, a take that fails while detached or whose caller goes.
@Suite struct HostPortsSeparateLossTests {
    let bench = SeparateBench()
    typealias Bench = SeparateBench

    /// A config forward live on the separate connection stays the one there is when the shared
    /// connection comes back: no second copy of it, which would find its own port taken.
    @Test func aReattachKeepsAConfigForwardOnTheSeparateConnection() async throws {
        bench.sharedOpener.configure(Bench.configured(8080))
        let tab = try await bench.tab()
        let hold = try await bench.hold()
        #expect(await bench.becomes(8080, .active(local: 8080, loopbacks: .both)))
        bench.mac.take(8080)
        bench.sharedOpener.made[0].lose()
        let ports = try await bench.ports()
        #expect(await eventually { await ports.lease == nil })
        let again = try await bench.shared.lease(for: bench.omarchy(), fresh: true)
        #expect(await eventually { await ports.lease != nil })
        await ports.forward(remote: 3000, destination: .localhost, localPort: nil)
        #expect(await bench.becomes(3000, .active(local: 3000, loopbacks: .both)))
        #expect(try await bench.state(of: 8080) == .active(local: 8080, loopbacks: .both))
        #expect(await ports.snapshot.forwarded.count == 2)
        #expect(bench.separateCalls() == Bench.both(8080) + Bench.both(3000))
        await hold.end()
        await again.end()
        await tab.end()
    }

    /// A forward the separate connection answers as lost, its end not yet announced: that
    /// connection is ended, and its forwards come back on a new one.
    @Test func aSeparateForwardLostUnannouncedComesBack() async throws {
        let tab = try await bench.tab()
        let hold = try await bench.hold(saved: [Bench.forward(5173)])
        #expect(await bench.becomes(5173, .active(local: 5173, loopbacks: .both)))
        bench.separateOpener.made[0].answer(.forward(3000, .ipv4), with: .connectionLost)
        let ports = try await bench.ports()
        await ports.forward(remote: 3000, destination: .localhost, localPort: nil)
        #expect(await bench.becomes(3000, .active(local: 3000, loopbacks: .both)))
        #expect(bench.separateCalls(1) == Bench.both(5173) + Bench.both(3000))
        #expect(bench.sharedCalls() == [])
        await hold.end()
        await tab.end()
    }

    /// A take that fails while the shared connection is lost too is the network's answer: the
    /// host is not marked shared only.
    @Test func aFailureWhileDetachedIsNotRemembered() async throws {
        bench.separateOpener.hold()
        bench.separateOpener.failNext(.exited(status: 255, failure: .unreachable))
        let tab = try await bench.tab()
        let hold = try await bench.hold()
        let ports = try await bench.ports()
        let forwarding = Task { await ports.forward(remote: 5173, destination: .localhost, localPort: nil) }
        #expect(await eventually { bench.separateOpener.waitingCount == 1 })
        bench.sharedOpener.made[0].lose()
        #expect(await eventually { await ports.lease == nil })
        bench.separateOpener.release()
        _ = await forwarding.value
        let again = try await bench.shared.lease(for: bench.omarchy(), fresh: true)
        #expect(await bench.becomes(5173, .active(local: 5173, loopbacks: .both)))
        #expect(bench.separateCalls() == Bench.both(5173))
        #expect(bench.sharedCalls(1) == [])
        await hold.end()
        await again.end()
        await tab.end()
    }

    /// A separate connection lost before it carried a forward is a failed open: no new one is
    /// opened after it, and the forwards go on the shared connection.
    @Test func aSeparateLostBeforeItsFirstForwardFallsBack() async throws {
        bench.separateOpener.answerEach(.forward(5173, .ipv4), with: .connectionLost)
        let tab = try await bench.tab()
        let hold = try await bench.hold(saved: [Bench.forward(5173)])
        #expect(await bench.becomes(5173, .active(local: 5173, loopbacks: .both)))
        #expect(bench.sharedCalls() == Bench.both(5173))
        #expect(bench.separateOpener.opens == 1)
        #expect(try !bench.mayOpenSeparate())
        await hold.end()
        await tab.end()
    }

    /// A config line for a host port a person's forward on the separate connection already
    /// carries, on another Mac port, is still forwarded at a reattach.
    @Test func aReattachAddsAConfigLineOnAnotherMacPort() async throws {
        let tab = try await bench.tab()
        let hold = try await bench.hold()
        let ports = try await bench.ports()
        await ports.forward(remote: 8080, destination: .localhost, localPort: nil)
        #expect(await bench.becomes(8080, .active(local: 8080, loopbacks: .both)))
        bench.sharedOpener.configure(
            ConfiguredForwards(
                local: [ConfiguredForward(forward: Bench.forward(9000, remote: 8080), bind: nil)],
                notApplied: []))
        bench.sharedOpener.made[0].lose()
        #expect(await eventually { await ports.lease == nil })
        let again = try await bench.shared.lease(for: bench.omarchy(), fresh: true)
        #expect(await eventually { bench.separateCalls() == Bench.both(8080) + Bench.both(9000) })
        #expect(await ports.snapshot.forwarded.count == 2)
        await hold.end()
        await again.end()
        await tab.end()
    }

    /// A config forward live on the separate connection goes when the config drops its line.
    @Test func aReattachDropsAConfigForwardTheConfigDropped() async throws {
        bench.sharedOpener.configure(Bench.configured(8080))
        let tab = try await bench.tab()
        let hold = try await bench.hold()
        #expect(await bench.becomes(8080, .active(local: 8080, loopbacks: .both)))
        bench.sharedOpener.configure(Bench.configured(9090))
        bench.sharedOpener.made[0].lose()
        let ports = try await bench.ports()
        #expect(await eventually { await ports.lease == nil })
        let again = try await bench.shared.lease(for: bench.omarchy(), fresh: true)
        #expect(await bench.becomes(9090, .active(local: 9090, loopbacks: .both)))
        #expect(try await bench.state(of: 8080) == nil)
        #expect(bench.separateCalls() == Bench.both(8080) + Bench.cancels(8080) + Bench.both(9090))
        await hold.end()
        await again.end()
        await tab.end()
    }

    /// A config forward live on the separate connection whose line the config dropped, its
    /// cancel refused: it stays, no longer the config's.
    @Test func aRefusedCancelOfADroppedConfigForwardKeepsItAsManual() async throws {
        bench.sharedOpener.configure(Bench.configured(8080))
        let tab = try await bench.tab()
        let hold = try await bench.hold()
        #expect(await bench.becomes(8080, .active(local: 8080, loopbacks: .both)))
        bench.separateOpener.made[0].answer(.cancel(8080, .ipv4), with: .failed)
        bench.sharedOpener.configure(.none)
        bench.sharedOpener.made[0].lose()
        let ports = try await bench.ports()
        #expect(await eventually { await ports.lease == nil })
        let again = try await bench.shared.lease(for: bench.omarchy(), fresh: true)
        #expect(await eventually { bench.separateCalls() == Bench.both(8080) + Bench.cancels(8080) })
        #expect(await eventually { await ports.lease != nil })
        // The attachment applies the refusal after it sets its lease, so the row is waited for.
        let active = ForwardState.active(local: 8080, loopbacks: .both)
        _ = await eventually {
            let row = await ports.snapshot.forwarded.first { $0.remotePort == 8080 }
            return row?.state == active && row?.kind == .manual
        }
        let row = await ports.snapshot.forwarded.first { $0.remotePort == 8080 }
        #expect(row?.state == active)
        #expect(row?.kind == .manual)
        await hold.end()
        await again.end()
        await tab.end()
    }

    /// A stop while that cancel is under way, the cancel then refused: the stop cancels it
    /// again and forgets it.
    @Test func aStopDuringADroppedConfigForwardsCancelStillStopsIt() async throws {
        bench.sharedOpener.configure(Bench.configured(8080))
        let tab = try await bench.tab()
        let hold = try await bench.hold()
        #expect(await bench.becomes(8080, .active(local: 8080, loopbacks: .both)))
        let ports = try await bench.ports()
        let id = try #require(await ports.snapshot.forwarded.first?.id)
        bench.separateOpener.made[0].answer(.cancel(8080, .ipv4), with: .failed)
        bench.separateOpener.made[0].block(.cancel(8080, .ipv4))
        bench.sharedOpener.configure(.none)
        bench.sharedOpener.made[0].lose()
        #expect(await eventually { await ports.lease == nil })
        let again = try await bench.shared.lease(for: bench.omarchy(), fresh: true)
        #expect(await eventually { bench.separateOpener.made[0].isParked(.cancel(8080, .ipv4)) })
        let stopping = Task(priority: .high) { await ports.stop(id) }
        #expect(await eventually { await ports.stopsAfterCancel[id] != nil })
        bench.separateOpener.made[0].release(.cancel(8080, .ipv4))
        await stopping.value
        #expect(await eventually { await ports.snapshot.forwarded.isEmpty })
        #expect(bench.separateCalls() == Bench.both(8080) + Bench.cancels(8080) + Bench.cancels(8080))
        await hold.end()
        await again.end()
        await tab.end()
    }

    /// The caller whose forward began the take going away doesn't cancel it: the forwards are
    /// applied once it opens.
    @Test func aCallerGoneDoesntStallTheOpen() async throws {
        bench.separateOpener.hold()
        let tab = try await bench.tab()
        let hold = try await bench.hold()
        let ports = try await bench.ports()
        let forwarding = Task { await ports.forward(remote: 3000, destination: .localhost, localPort: nil) }
        #expect(await eventually { bench.separateOpener.waitingCount == 1 })
        forwarding.cancel()
        bench.separateOpener.release()
        _ = await forwarding.value
        #expect(await bench.becomes(3000, .active(local: 3000, loopbacks: .both)))
        #expect(bench.separateCalls() == Bench.both(3000))
        #expect(try bench.mayOpenSeparate())
        await hold.end()
        await tab.end()
    }

    /// The separate connections closed, as at quit, is no loss: its forwards wait, no new
    /// connection is opened for them, and the host isn't marked shared only.
    @Test func aClosedSeparateConnectionIsNotReopened() async throws {
        let tab = try await bench.tab()
        let hold = try await bench.hold(saved: [Bench.forward(5173)])
        #expect(await bench.becomes(5173, .active(local: 5173, loopbacks: .both)))
        await bench.separate.closeAll()
        #expect(await bench.becomes(5173, .waiting))
        try await Task.sleep(for: .milliseconds(100))
        #expect(bench.separateOpener.made.count == 1)
        #expect(try await bench.state(of: 5173) == .waiting)
        #expect(try bench.mayOpenSeparate())
        await hold.end()
        await tab.end()
    }

    /// A forward under way when the separate connections close, as at quit, fails as lost
    /// before the close has ended the connection: no new connection is opened for it.
    @Test func aForwardCutByTheCloseOpensNoNewConnection() async throws {
        let tab = try await bench.tab()
        let hold = try await bench.hold(saved: [Bench.forward(3000)])
        #expect(await bench.becomes(3000, .active(local: 3000, loopbacks: .both)))
        let connection = bench.separateOpener.made[0]
        connection.answer(.forward(5173, .ipv4), with: .connectionLost)
        connection.block(.forward(5173, .ipv4))
        connection.block(.close)
        let ports = try await bench.ports()
        let forwarding = Task { await ports.forward(remote: 5173, destination: .localhost, localPort: nil) }
        #expect(await eventually { connection.isParked(.forward(5173, .ipv4)) })
        let closing = Task { await bench.separate.closeAll() }
        #expect(await eventually { connection.isParked(.close) })
        connection.release(.forward(5173, .ipv4))
        _ = await forwarding.value
        try await Task.sleep(for: .milliseconds(100))
        #expect(bench.separateOpener.opens == 1)
        connection.release(.close)
        await closing.value
        #expect(try await bench.state(of: 5173) == .waiting)
        #expect(try bench.mayOpenSeparate())
        await hold.end()
        await tab.end()
    }
}
