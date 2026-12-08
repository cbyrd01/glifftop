import GliffInput
import GliffProtocol
import Synchronization
import Testing

@testable import GliffSession

/// gliff 0.5's `lock-state`: the host's Caps Lock follows the Mac's, and Num Lock is on.
@Suite struct LockStateFeatureTests {
    @Test func activationSendsTheLocks() async {
        let sent = Mutex<[([UInt8], String?)]>([])
        let feature = LockStateFeature(capsLock: { true })
        #expect(feature.name == GliffProtocol.Feature.lockState)
        #expect(feature.serverVariants.isEmpty)
        await feature.activate(FeatureContext { body, _, type in sent.withLock { $0.append((body, type)) } })
        let frames = sent.withLock { $0 }
        #expect(frames.map(\.0) == [ClientMessage.locks(caps: true, num: true).encoded])
        // Counted under its message's name, as the Locks the app sends later are.
        #expect(frames.map(\.1) == ["Locks"])
    }
}

#if os(macOS)
    extension SessionIntegrationTests {
        /// `lock-state` echoed: Locks at HelloAck, and an activation's before its motions.
        @Test func locksGoBeforeAnActivationsInput() async throws {
            var controller = Self.captured()
            let nudge = controller.activate(at: (x: 100, y: 50)).messages
            let outcome = try await session(
                ["input", "--feature", "lock-state", "--expect-locks", "2", "--expect-nudge"],
                features: [LockStateFeature(capsLock: { false })],
                onStatus: { status, session in
                    guard case .streaming = status else { return }
                    session.send(.locks(caps: true))
                    session.activate(nudge)
                    await session.disconnect()
                })
            #expect(outcome.serverFailure == nil)
            #expect(outcome.end == .disconnected)
        }

        /// A server that didn't echo `lock-state` (gliff 0.4.3) never gets a Locks.
        @Test func noLocksWithoutTheFeature() async throws {
            let outcome = try await session(
                ["input"], features: [LockStateFeature(capsLock: { true })],
                onStatus: { status, session in
                    guard case .streaming = status else { return }
                    session.send(.locks(caps: true))
                    await session.disconnect()
                })
            #expect(outcome.serverFailure == nil)
            #expect(outcome.end == .disconnected)
        }
    }
#endif
