import GliffTransport
import Testing

@testable import GliffMacros

/// The gate a session's connect waits at while its `before` macros run.
@Suite(.timeLimit(.minutes(1)))
struct BeforeGateTests {
    @Test func aWaitAfterTheSettleReturnsAtOnce() async throws {
        let gate = BeforeGate()
        gate.settle(.success(()))
        try await gate.wait()
    }

    @Test func aWaitBeforeTheSettleReturnsWhenItComes() async throws {
        let gate = BeforeGate()
        let waiting = Task { () async -> TransportError? in
            do throws(TransportError) {
                try await gate.wait()
                return nil
            } catch {
                return error
            }
        }
        try await Task.sleep(for: .milliseconds(50))
        gate.settle(.success(()))
        #expect(await waiting.value == nil)
    }

    @Test func everyWaitReturnsWhenTheSettleComes() async throws {
        let gate = BeforeGate()
        let waits = (0..<2).map { _ in
            Task { () async -> TransportError? in
                do throws(TransportError) {
                    try await gate.wait()
                    return nil
                } catch {
                    return error
                }
            }
        }
        try await Task.sleep(for: .milliseconds(50))
        gate.settle(.success(()))
        for wait in waits { #expect(await wait.value == nil) }
    }

    @Test func theFirstOutcomeHolds() async {
        let gate = BeforeGate()
        gate.settle(.failure(.exited(status: 1, failure: .macroFailed)))
        gate.settle(.success(()))
        await #expect(throws: TransportError.exited(status: 1, failure: .macroFailed)) {
            try await gate.wait()
        }
    }

    @Test func aCancelledWaitEndsCancelled() async throws {
        let gate = BeforeGate()
        let waiting = Task { () async -> TransportError? in
            do throws(TransportError) {
                try await gate.wait()
                return nil
            } catch {
                return error
            }
        }
        try await Task.sleep(for: .milliseconds(50))
        waiting.cancel()
        #expect(await waiting.value == .cancelled)
        gate.settle(.success(()))
    }
}
