import Foundation
import GliffTestSupport
import GliffTransport
import Synchronization
import Testing

@testable import GliffMacros

/// The session's transport with its `before` macros first (spec 3.2).
@Suite(.timeLimit(.minutes(1)))
struct BeforeSessionTransportTests {
    /// Records what happened, in order.
    final class Steps: Sendable {
        let list = Mutex<[String]>([])
        func add(_ step: String) { list.withLock { $0.append(step) } }
        var all: [String] { list.withLock { $0 } }
    }

    /// An inner transport that records its connect and fails it as told.
    struct Inner: Transport {
        let steps: Steps
        var failure: TransportError?

        func connect() async throws(TransportError) -> any ByteConnection {
            steps.add("connect")
            if let failure { throw failure }
            return Idle()
        }
    }

    /// A connection that carries nothing.
    struct Idle: ByteConnection {
        var incoming: AsyncThrowingStream<[UInt8], any Error> { AsyncThrowingStream { $0.finish() } }
        func write(_ bytes: [UInt8]) async throws(TransportError) {}
        func close() async {}
    }

    @Test func prepareRunsBeforeTheInnerConnects() async throws {
        let steps = Steps()
        let transport = BeforeSessionTransport(inner: Inner(steps: steps)) { steps.add("prepare") }
        _ = try await transport.connect()
        #expect(steps.all == ["prepare", "connect"])
    }

    @Test func aMacroFailureThrowsAndNeverConnectsTheInner() async throws {
        let steps = Steps()
        let transport = BeforeSessionTransport(inner: Inner(steps: steps)) { () throws(TransportError) in
            throw BeforeSessionTransport.macroFailed
        }
        await #expect(throws: BeforeSessionTransport.macroFailed) { try await transport.connect() }
        #expect(steps.all.isEmpty)
    }

    @Test func cancelDuringPrepareCancelsItAndNeverConnects() async throws {
        let steps = Steps()
        let waiting = AsyncStream<Void>.makeStream()
        let transport = BeforeSessionTransport(inner: Inner(steps: steps)) {
            waiting.continuation.yield()
            try? await Task.sleep(for: .seconds(60))
            steps.add("cancelled")
        }
        let task = Task { _ = try await transport.connect() }
        for await _ in waiting.stream { break }
        task.cancel()
        await #expect(throws: TransportError.cancelled) { try await task.value }
        #expect(steps.all == ["cancelled"])
    }

    @Test func aSignInFailurePassesThrough() async throws {
        let steps = Steps()
        let failure = TransportError.exited(status: 255, failure: .permissionDenied)
        let transport = BeforeSessionTransport(inner: Inner(steps: steps, failure: failure)) {}
        await #expect(throws: failure) { try await transport.connect() }
        #expect(steps.all == ["connect"])
    }

    @Test func aBeforeBatchsEndIsTheConnectsOutcome() throws {
        let failure = TransportError.exited(status: 255, failure: .permissionDenied)
        try #require(MacroAction.startSession.startResult).get()
        #expect(throws: BeforeSessionTransport.macroFailed) {
            try MacroAction.stopSession(MacroFailure(name: "Wake", result: .exited(1))).startResult?.get()
        }
        #expect(throws: failure) { try MacroAction.failStart(failure).startResult?.get() }
        #expect(MacroAction.closeQuestions.startResult == nil)
        #expect(MacroAction.cancel([]).startResult == nil)
    }
}
