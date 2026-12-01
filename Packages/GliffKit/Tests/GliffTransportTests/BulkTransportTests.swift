import GliffTestSupport
import Synchronization
import Testing

@testable import GliffTransport

/// A channel for forwards' and files' traffic: on the separate connection first, on the shared
/// one when the separate one doesn't open.
@Suite struct BulkTransportTests {
    /// Counts its connects; fails with `failure` when one is set, else hands out a `FakeChannel`.
    final class Counting: Transport {
        private let state = Mutex((connects: 0, failure: TransportError?.none))
        init(failing failure: TransportError? = nil) { state.withLock { $0.failure = failure } }
        var connects: Int { state.withLock { $0.connects } }
        func connect() async throws(TransportError) -> any ByteConnection {
            let failure = state.withLock { state in
                state.connects += 1
                return state.failure
            }
            if let failure { throw failure }
            return FakeChannel()
        }
    }

    let route = BulkRoute(
        shared: HostConnections(open: FakeOpener().open), separate: HostConnections(open: FakeOpener().open))

    func omarchy() throws -> SSHTarget { try SSHTarget("omarchy") }

    /// A route over two `HostConnections`, each on its own `FakeOpener`.
    static func opened() -> (route: BulkRoute, shared: FakeOpener, separate: FakeOpener) {
        let (shared, separate) = (FakeOpener(), FakeOpener())
        let route = BulkRoute(
            shared: HostConnections(open: shared.open), separate: HostConnections(open: separate.open))
        return (route, shared, separate)
    }

    func bulk(separate: Counting, shared: Counting) throws -> BulkTransport {
        try BulkTransport(route: route, target: omarchy(), separate: separate, shared: shared)
    }

    @Test func onItConnectsSeparately() async throws {
        let (separate, shared) = (Counting(), Counting())
        _ = try await bulk(separate: separate, shared: shared).connect()
        #expect(separate.connects == 1)
        #expect(shared.connects == 0)
    }

    @Test func offItConnectsShared() async throws {
        let (separate, shared) = (Counting(), Counting())
        route.setUsesSeparate(false)
        _ = try await bulk(separate: separate, shared: shared).connect()
        #expect(separate.connects == 0)
        #expect(shared.connects == 1)
    }

    @Test(
        arguments: [
            ConnectFailure.permissionDenied, .agentRefused, .unknownHostKey, .hostKeyUnchecked, .unreachable,
            .signInTimedOut, .noRoomOnConnection, .channelRefused, .other("x"),
        ].map { TransportError.exited(status: 255, failure: $0) } + [.launchFailed("no ssh")])
    func aFailedOpenFallsBack(_ error: TransportError) async throws {
        let (separate, shared) = (Counting(failing: error), Counting())
        _ = try await bulk(separate: separate, shared: shared).connect()
        #expect(shared.connects == 1)
        #expect(try route.mayOpenSeparate(for: omarchy()) == false)
    }

    @Test func aCancelIsNotAFailure() async throws {
        let (separate, shared) = (Counting(failing: .cancelled), Counting())
        await #expect(throws: TransportError.cancelled) {
            _ = try await bulk(separate: separate, shared: shared).connect()
        }
        #expect(shared.connects == 0)
        #expect(try route.mayOpenSeparate(for: omarchy()))
    }

    @Test func aRememberedFailureSkipsTheSeparateTry() async throws {
        let separate = Counting(failing: .exited(status: 255, failure: .permissionDenied))
        let shared = Counting()
        _ = try await bulk(separate: separate, shared: shared).connect()
        _ = try await bulk(separate: separate, shared: shared).connect()
        #expect(separate.connects == 1)
        #expect(shared.connects == 2)
    }

    @Test func theSharedFailureIsTheAnswer() async throws {
        let separate = Counting(failing: .exited(status: 255, failure: .permissionDenied))
        let shared = Counting(failing: .exited(status: 255, failure: .unreachable))
        await #expect(throws: TransportError.exited(status: 255, failure: .unreachable)) {
            _ = try await bulk(separate: separate, shared: shared).connect()
        }
    }

    /// Forwards' bytes on the separate connection are never heard, so a new channel queued
    /// behind a busy forward on a slow link gets a minute before the link is judged dead.
    @Test func aSeparateChannelIsJudgedSilentOnlyAfterAMinute() async throws {
        let (route, _, separateOpener) = Self.opened()
        let clock = ManualClock()
        _ = try await BulkTransport(
            route: route, target: omarchy(), request: .subsystem("sftp"), asker: nil, clock: clock
        ).connect()
        #expect(await clock.waitForSleepers(1))
        clock.advance(by: .seconds(59))
        try await Task.sleep(for: .milliseconds(50))
        #expect(separateOpener.made.first?.invalidateCount == 0)
        clock.advance(by: .seconds(1))
        #expect(await eventually { separateOpener.made.first?.invalidateCount == 1 })
    }

    @Test func theSeparateOpenGetsNoAsker() async throws {
        let (route, sharedOpener, separateOpener) = Self.opened()
        _ = try await BulkTransport(
            route: route, target: omarchy(), request: .subsystem("sftp"),
            asker: HostConnectionsAskingTests.secret()
        ).connect()
        #expect(separateOpener.askedWith == [false])
        #expect(separateOpener.made.first?.requests == [.subsystem("sftp")])
        #expect(sharedOpener.calls == 0)
    }

    @Test func theFallbackAsksThroughTheCallersAsker() async throws {
        let (route, sharedOpener, separateOpener) = Self.opened()
        separateOpener.failNext(.exited(status: 255, failure: .permissionDenied))
        _ = try await BulkTransport(
            route: route, target: omarchy(), request: .command("true"),
            asker: HostConnectionsAskingTests.secret()
        ).connect()
        #expect(sharedOpener.askedWith == [true])
        #expect(sharedOpener.made.first?.requests == [.command("true")])
    }

    @Test func aFailureOfBothIsNotRemembered() async throws {
        let separate = Counting(failing: .exited(status: 255, failure: .unreachable))
        let shared = Counting(failing: .exited(status: 255, failure: .unreachable))
        _ = try? await bulk(separate: separate, shared: shared).connect()
        #expect(try route.mayOpenSeparate(for: omarchy()))
    }

    @Test func aFailureOnceCancelledIsNotRemembered() async throws {
        let separate = Stalling()
        let bulk = try BulkTransport(route: route, target: omarchy(), separate: separate, shared: Counting())
        let connecting = Task { try await bulk.connect() }
        #expect(await eventually { separate.isWaiting })
        connecting.cancel()
        await #expect(throws: TransportError.cancelled) { _ = try await connecting.value }
        #expect(try route.mayOpenSeparate(for: omarchy()))
    }

    @Test func aFailureFromBeforeAConnectIsNotRemembered() async throws {
        let separate = Stalling()
        let bulk = try BulkTransport(route: route, target: omarchy(), separate: separate, shared: Counting())
        let connecting = Task { try await bulk.connect() }
        #expect(await eventually { separate.isWaiting })
        try route.separateFailed(for: omarchy())
        try route.connected(omarchy())
        separate.fail()
        _ = try await connecting.value
        #expect(try route.mayOpenSeparate(for: omarchy()))
    }

    /// Waits until told to fail, or until its task is cancelled, and then fails as ssh killed
    /// mid-open does.
    final class Stalling: Transport {
        private let state = Mutex((waiting: false, failed: false))
        var isWaiting: Bool { state.withLock { $0.waiting } }
        func fail() { state.withLock { $0.failed = true } }
        func connect() async throws(TransportError) -> any ByteConnection {
            state.withLock { $0.waiting = true }
            while !Task.isCancelled, !state.withLock({ $0.failed }) {
                try? await Task.sleep(for: .milliseconds(5))
            }
            throw .exited(status: 255, failure: .other("killed"))
        }
    }
}
