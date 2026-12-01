import GliffTestSupport
import GliffTransport
import Testing

@testable import GliffPorts

/// The setting changed: forwards move to the connection it now picks, on their Mac ports.
@Suite struct HostPortsMoveTests {
    let bench = SeparateBench()
    typealias Bench = SeparateBench

    @Test func turningItOffMovesForwardsOnTheirPorts() async throws {
        let tab = try await bench.tab()
        let hold = try await bench.hold(saved: [Bench.forward(5173)])
        #expect(await bench.becomes(5173, .active(local: 5173, loopbacks: .both)))
        bench.route.setUsesSeparate(false)
        #expect(await eventually { bench.sharedCalls() == Bench.both(5173) })
        #expect(bench.separateCalls() == Bench.both(5173) + Bench.cancels(5173))
        #expect(try await bench.state(of: 5173) == .active(local: 5173, loopbacks: .both))
        await hold.end()
        await tab.end()
    }

    @Test func turningItOnMovesThemBack() async throws {
        bench.route.setUsesSeparate(false)
        let tab = try await bench.tab()
        let hold = try await bench.hold(saved: [Bench.forward(5173)])
        #expect(await bench.becomes(5173, .active(local: 5173, loopbacks: .both)))
        bench.route.setUsesSeparate(true)
        #expect(await eventually { bench.separateCalls() == Bench.both(5173) })
        #expect(bench.sharedCalls() == Bench.both(5173) + Bench.cancels(5173))
        #expect(try await bench.state(of: 5173) == .active(local: 5173, loopbacks: .both))
        await hold.end()
        await tab.end()
    }

    /// The port a move just freed is its own: it is asked for again with no check.
    @Test func aMoveSkipsTheLoopbackCheck() async throws {
        let tab = try await bench.tab()
        let hold = try await bench.hold(saved: [Bench.forward(5173)])
        #expect(await bench.becomes(5173, .active(local: 5173, loopbacks: .both)))
        bench.mac.take(5173)
        let checked = bench.mac.checked.count
        bench.route.setUsesSeparate(false)
        #expect(await eventually { bench.sharedCalls() == Bench.both(5173) })
        #expect(try await bench.state(of: 5173) == .active(local: 5173, loopbacks: .both))
        #expect(!bench.mac.checked.dropFirst(checked).contains(5173))
        await hold.end()
        await tab.end()
    }

    @Test func anIPv4OnlyForwardMovesOnIPv4Only() async throws {
        bench.mac.ipv4Only(5173)
        let tab = try await bench.tab()
        let hold = try await bench.hold(saved: [Bench.forward(5173)])
        #expect(await bench.becomes(5173, .active(local: 5173, loopbacks: .ipv4Only)))
        bench.route.setUsesSeparate(false)
        #expect(await eventually { bench.sharedCalls() == [.forward(5173, .ipv4)] })
        #expect(try await bench.state(of: 5173) == .active(local: 5173, loopbacks: .ipv4Only))
        await hold.end()
        await tab.end()
    }

    @Test func aRefusedMoveFallsBackToTheChooser() async throws {
        let tab = try await bench.tab()
        let hold = try await bench.hold(saved: [Bench.forward(5173)])
        #expect(await bench.becomes(5173, .active(local: 5173, loopbacks: .both)))
        let ports = try await bench.ports()
        let id = try #require(await ports.snapshot.forwarded.first?.id)
        bench.sharedOpener.made[0].answer(.forward(5173, .ipv4), with: .localPortInUse)
        bench.route.setUsesSeparate(false)
        #expect(await bench.becomes(5173, .active(local: 5174, loopbacks: .both)))
        #expect(await ports.snapshot.notices == [.moved(id: id, remote: 5173, from: 5173, to: 5174)])
        await hold.end()
        await tab.end()
    }

    @Test func aRefusedMoveOfAConfigForwardFails() async throws {
        bench.sharedOpener.configure(Bench.configured(8080))
        let tab = try await bench.tab()
        let hold = try await bench.hold()
        #expect(await bench.becomes(8080, .active(local: 8080, loopbacks: .both)))
        bench.sharedOpener.made[0].answer(.forward(8080, .ipv4), with: .localPortInUse)
        bench.route.setUsesSeparate(false)
        #expect(await bench.becomes(8080, .failed(.localPortInUse)))
        await hold.end()
        await tab.end()
    }

    @Test func aRefusedCancelKeepsItWhereItIs() async throws {
        let tab = try await bench.tab()
        let hold = try await bench.hold(saved: [Bench.forward(5173)])
        #expect(await bench.becomes(5173, .active(local: 5173, loopbacks: .both)))
        bench.separateOpener.made[0].answer(.cancel(5173, .ipv4), with: .failed)
        bench.route.setUsesSeparate(false)
        #expect(await eventually { bench.separateCalls() == Bench.both(5173) + Bench.cancels(5173) })
        try await bench.ports().forward(remote: 3000, destination: .localhost, localPort: nil)
        #expect(await bench.becomes(3000, .active(local: 3000, loopbacks: .both)))
        #expect(try await bench.state(of: 5173) == .active(local: 5173, loopbacks: .both))
        #expect(bench.sharedCalls() == Bench.both(3000))
        await hold.end()
        await tab.end()
    }

    /// Off, the separate lease is kept, so a TCP connection through a moved forward isn't cut.
    @Test func theSeparateLeaseOutlivesTheSwitchOff() async throws {
        let tab = try await bench.tab()
        let hold = try await bench.hold(saved: [Bench.forward(5173)])
        #expect(await bench.becomes(5173, .active(local: 5173, loopbacks: .both)))
        bench.route.setUsesSeparate(false)
        #expect(await eventually { bench.sharedCalls() == Bench.both(5173) })
        bench.separateClock.advance(by: .seconds(20))
        #expect(!bench.separateOpener.made[0].isClosed)
        await hold.end()
        #expect(await bench.clock.waitForSleepers(1))
        bench.clock.advance(by: .seconds(10))
        #expect(await bench.separateClock.waitForSleepers(1))
        bench.separateClock.advance(by: .seconds(10))
        #expect(await eventually { bench.separateOpener.made[0].isClosed })
        await tab.end()
    }

    @Test func aChangeWhileDetachedMovesAtTheNextAttach() async throws {
        let tab = try await bench.tab()
        let hold = try await bench.hold(saved: [Bench.forward(5173)])
        #expect(await bench.becomes(5173, .active(local: 5173, loopbacks: .both)))
        bench.sharedOpener.made[0].lose()
        let ports = try await bench.ports()
        #expect(await eventually { await ports.lease == nil })
        bench.route.setUsesSeparate(false)
        let again = try await bench.shared.lease(for: bench.omarchy(), fresh: true)
        #expect(await eventually { bench.sharedCalls(1) == Bench.both(5173) })
        #expect(bench.separateCalls() == Bench.both(5173) + Bench.cancels(5173))
        #expect(try await bench.state(of: 5173) == .active(local: 5173, loopbacks: .both))
        await hold.end()
        await again.end()
        await tab.end()
    }

    @Test func onWhenTheSeparateWontOpenStaysShared() async throws {
        bench.route.setUsesSeparate(false)
        let tab = try await bench.tab()
        let hold = try await bench.hold(saved: [Bench.forward(5173)])
        #expect(await bench.becomes(5173, .active(local: 5173, loopbacks: .both)))
        bench.separateOpener.failNext(.exited(status: 255, failure: .unreachable))
        bench.route.setUsesSeparate(true)
        #expect(await eventually { bench.separateOpener.opens == 1 })
        #expect(await eventually { (try? bench.mayOpenSeparate()) == false })
        try await bench.ports().forward(remote: 3000, destination: .localhost, localPort: nil)
        #expect(try await bench.state(of: 5173) == .active(local: 5173, loopbacks: .both))
        #expect(bench.sharedCalls() == Bench.both(5173) + Bench.both(3000))
        await hold.end()
        await tab.end()
    }

    @Test func rapidTogglesSettleOnTheLastChoice() async throws {
        let tab = try await bench.tab()
        let hold = try await bench.hold(saved: [Bench.forward(5173)])
        #expect(await bench.becomes(5173, .active(local: 5173, loopbacks: .both)))
        bench.route.setUsesSeparate(false)
        bench.route.setUsesSeparate(true)
        bench.route.setUsesSeparate(false)
        let separate = { bench.separateOpener.made.flatMap(\.calls) }
        #expect(await eventually { Self.net(bench.sharedCalls()) == [.ipv4: 1, .ipv6: 1] })
        #expect(await eventually { Self.net(separate()) == [.ipv4: 0, .ipv6: 0] })
        #expect(await bench.becomes(5173, .active(local: 5173, loopbacks: .both)))
        await hold.end()
        await tab.end()
    }

    @Test func aWaitingForwardGoesToTheNewChoice() async throws {
        bench.route.setUsesSeparate(false)
        let tab = try await bench.tab()
        let hold = try await bench.hold(saved: [Bench.forward(5173)])
        #expect(await bench.becomes(5173, .active(local: 5173, loopbacks: .both)))
        bench.sharedOpener.made[0].lose()
        #expect(await bench.becomes(5173, .waiting))
        bench.route.setUsesSeparate(true)
        let again = try await bench.shared.lease(for: bench.omarchy(), fresh: true)
        #expect(await eventually { bench.separateCalls() == Bench.both(5173) })
        #expect(await bench.becomes(5173, .active(local: 5173, loopbacks: .both)))
        #expect(bench.sharedCalls() == Bench.both(5173))
        #expect(bench.sharedCalls(1) == [])
        await hold.end()
        await again.end()
        await tab.end()
    }

    /// A stop while the move's cancel is under way forgets the forward: it isn't applied again.
    @Test func aStopDuringAMoveForgetsIt() async throws {
        let tab = try await bench.tab()
        let hold = try await bench.hold(saved: [Bench.forward(5173)])
        #expect(await bench.becomes(5173, .active(local: 5173, loopbacks: .both)))
        let ports = try await bench.ports()
        let id = try #require(await ports.snapshot.forwarded.first?.id)
        bench.separateOpener.made[0].block(.cancel(5173, .ipv4))
        bench.route.setUsesSeparate(false)
        #expect(await eventually { bench.separateOpener.made[0].isParked(.cancel(5173, .ipv4)) })
        #expect(try await bench.state(of: 5173) == .waiting)
        let stopping = Task(priority: .high) { await ports.stop(id) }
        #expect(await bench.becomes(5173, .stopping))
        bench.separateOpener.made[0].release(.cancel(5173, .ipv4))
        await stopping.value
        #expect(await ports.snapshot.forwarded.isEmpty)
        await ports.forward(remote: 3000, destination: .localhost, localPort: nil)
        #expect(await bench.becomes(3000, .active(local: 3000, loopbacks: .both)))
        #expect(bench.sharedCalls() == Bench.both(3000))
        await hold.end()
        await tab.end()
    }

    /// A forward that came to wait while a move's cancel ran (a new hold's saved port) is applied
    /// after the move, so it can't take the Mac port the move just freed.
    @Test func aMoveKeepsItsPortFromAForwardWaitingMeanwhile() async throws {
        let tab = try await bench.tab()
        let hold = try await bench.hold()
        let ports = try await bench.ports()
        await ports.forward(remote: 5173, destination: .localhost, localPort: nil)
        #expect(await bench.becomes(5173, .active(local: 5173, loopbacks: .both)))
        bench.sharedOpener.made[0].bindExclusively()
        bench.separateOpener.made[0].block(.cancel(5173, .ipv4))
        bench.route.setUsesSeparate(false)
        #expect(await eventually { bench.separateOpener.made[0].isParked(.cancel(5173, .ipv4)) })
        let second = try await bench.hold(saved: [Bench.forward(5173, remote: 9000)])
        #expect(await bench.becomes(9000, .waiting))
        bench.separateOpener.made[0].release(.cancel(5173, .ipv4))
        #expect(await bench.becomes(9000, .active(local: 5174, loopbacks: .both)))
        #expect(try await bench.state(of: 5173) == .active(local: 5173, loopbacks: .both))
        await second.end()
        await hold.end()
        await tab.end()
    }

    /// A stop while the move's cancel is under way, the cancel then refused: the stop cancels
    /// it again, where it was, and forgets it.
    @Test func aStopDuringARefusedMoveStillStopsIt() async throws {
        let tab = try await bench.tab()
        let hold = try await bench.hold(saved: [Bench.forward(5173)])
        #expect(await bench.becomes(5173, .active(local: 5173, loopbacks: .both)))
        let ports = try await bench.ports()
        let id = try #require(await ports.snapshot.forwarded.first?.id)
        bench.separateOpener.made[0].answer(.cancel(5173, .ipv4), with: .failed)
        bench.separateOpener.made[0].block(.cancel(5173, .ipv4))
        bench.route.setUsesSeparate(false)
        #expect(await eventually { bench.separateOpener.made[0].isParked(.cancel(5173, .ipv4)) })
        let stopping = Task(priority: .high) { await ports.stop(id) }
        #expect(await bench.becomes(5173, .stopping))
        bench.separateOpener.made[0].release(.cancel(5173, .ipv4))
        await stopping.value
        #expect(await ports.snapshot.forwarded.isEmpty)
        #expect(bench.separateCalls() == Bench.both(5173) + Bench.cancels(5173) + Bench.cancels(5173))
        #expect(bench.sharedCalls() == [])
        await hold.end()
        await tab.end()
    }

    /// The new connection lost while a move applies it: the next apply checks the port, and a
    /// port something else holds gives the forward another, with a notice.
    @Test func aMoveLostOnTheWayChecksItsPortAgain() async throws {
        let (tab, hold, ports) = try await lostMove()
        let id = try #require(await ports.snapshot.forwarded.first?.id)
        bench.mac.take(5173)
        let again = try await bench.shared.lease(for: bench.omarchy(), fresh: true)
        #expect(await bench.becomes(5173, .active(local: 5174, loopbacks: .both)))
        #expect(bench.sharedCalls(1) == Bench.both(5174))
        #expect(await ports.snapshot.notices == [.moved(id: id, remote: 5173, from: 5173, to: 5174)])
        await hold.end()
        await again.end()
        await tab.end()
    }

    /// The same with the port free: the check finds it so, and the forward keeps it.
    @Test func aMoveLostOnTheWayKeepsAFreePort() async throws {
        let (tab, hold, _) = try await lostMove()
        let checked = bench.mac.checked.count
        let again = try await bench.shared.lease(for: bench.omarchy(), fresh: true)
        #expect(await eventually { bench.sharedCalls(1) == Bench.both(5173) })
        #expect(try await bench.state(of: 5173) == .active(local: 5173, loopbacks: .both))
        #expect(bench.mac.checked.dropFirst(checked).contains(5173))
        await hold.end()
        await again.end()
        await tab.end()
    }

    /// A move lost on the way still goes first on the next connection, so a forward that came
    /// to wait meanwhile can't take the Mac port it freed.
    @Test func aLostMoveKeepsItsPortFromAForwardWaitingMeanwhile() async throws {
        let tab = try await bench.tab()
        let hold = try await bench.hold()
        let ports = try await bench.ports()
        await ports.forward(remote: 5173, destination: .localhost, localPort: nil)
        #expect(await bench.becomes(5173, .active(local: 5173, loopbacks: .both)))
        bench.sharedOpener.made[0].answer(.forward(5173, .ipv4), with: .connectionLost)
        bench.route.setUsesSeparate(false)
        #expect(await eventually { await ports.lease == nil })
        bench.sharedOpener.made[0].lose()
        let second = try await bench.hold(saved: [Bench.forward(5173, remote: 9000)])
        #expect(await bench.becomes(9000, .waiting))
        bench.sharedOpener.bindEachExclusively()
        let again = try await bench.shared.lease(for: bench.omarchy(), fresh: true)
        #expect(await bench.becomes(9000, .active(local: 5174, loopbacks: .both)))
        #expect(try await bench.state(of: 5173) == .active(local: 5173, loopbacks: .both))
        await second.end()
        await hold.end()
        await again.end()
        await tab.end()
    }

    /// A saved forward on 5173 whose move to the shared connection was lost on the way, the
    /// shared connection then gone: it waits for the next one.
    private func lostMove() async throws -> (tab: HostLease, hold: PortsHold, ports: HostPorts) {
        let tab = try await bench.tab()
        let hold = try await bench.hold(saved: [Bench.forward(5173)])
        #expect(await bench.becomes(5173, .active(local: 5173, loopbacks: .both)))
        let ports = try await bench.ports()
        bench.sharedOpener.made[0].answer(.forward(5173, .ipv4), with: .connectionLost)
        bench.route.setUsesSeparate(false)
        #expect(await eventually { await ports.lease == nil })
        bench.sharedOpener.made[0].lose()
        return (tab, hold, ports)
    }

    /// Forwards minus cancels, per loopback.
    static func net(_ calls: [PortsCall]) -> [Loopback: Int] {
        calls.reduce(into: [.ipv4: 0, .ipv6: 0]) { net, call in
            switch call {
            case .forward(_, let loopback): net[loopback, default: 0] += 1
            case .cancel(_, let loopback): net[loopback, default: 0] -= 1
            case .close: break
            }
        }
    }
}
