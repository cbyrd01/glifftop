import GliffTestSupport
import Synchronization
import Testing

@testable import GliffTransport

@Suite(.timeLimit(.minutes(1))) struct UnreadBytesTests {
    let unread = UnreadBytes()

    /// A reader that stays behind still frees each chunk it takes.
    @Test func takenChunksAreFreed() async throws {
        let large = [UInt8](repeating: 0, count: UnreadBytes.mergedSize)
        var iterator = unread.stream().makeAsyncIterator()
        #expect(unread.append(large))
        for _ in 0..<1_000 {
            #expect(unread.append(large))
            _ = try await iterator.next()
        }
        #expect(unread.storedChunks <= 2)
    }

    /// Tiny writes cost a chunk each only up to `mergedSize`, and arrive in order.
    @Test func smallChunksAreMerged() async throws {
        for i in 0..<10_000 { #expect(unread.append([UInt8(truncatingIfNeeded: i)])) }
        #expect(unread.storedChunks == 1)
        unread.finish()
        var bytes: [UInt8] = []
        for try await chunk in unread.stream() { bytes += chunk }
        #expect(bytes == (0..<10_000).map { UInt8(truncatingIfNeeded: $0) })
    }

    @Test func theEndComesOnce() async throws {
        var iterator = unread.stream().makeAsyncIterator()
        #expect(unread.append([7]))
        unread.finish(throwing: TransportError.cancelled)
        #expect(try await iterator.next() == [7])
        var thrown: (any Error)?
        do { _ = try await iterator.next() } catch { thrown = error }
        #expect(thrown as? TransportError == .cancelled)
        #expect(try await iterator.next() == nil)
    }

    /// A reader already waiting when the end comes gets it once too.
    @Test func aWaitingReaderGetsTheEndOnce() async throws {
        let stream = unread.stream()
        let reader = Task {
            var iterator = stream.makeAsyncIterator()
            var thrown: (any Error)?
            do { _ = try await iterator.next() } catch { thrown = error }
            return (thrown as? TransportError, try await iterator.next())
        }
        try await Task.sleep(for: .milliseconds(100))
        unread.finish(throwing: TransportError.cancelled)
        let (thrown, after) = try await reader.valueWithin()
        #expect(thrown == .cancelled)
        #expect(after == nil)
    }

    /// The end lets go of the hook, so whatever it holds isn't kept by the bytes.
    @Test func theEndDropsTheHook() async throws {
        final class Owner: Sendable {}
        weak var owner: Owner?
        do {
            let held = Owner()
            owner = held
            unread.whenReaderGone { _ = held }
        }
        #expect(owner != nil)
        unread.finish()
        #expect(owner == nil)
    }

    /// Past the limit a chunk is refused, and nothing more is held.
    @Test func pastTheLimitIsRefused() {
        let quarter = [UInt8](repeating: 0, count: UnreadBytes.limit / 4)
        for _ in 0..<4 { #expect(unread.append(quarter)) }
        #expect(!unread.append([1]))
        #expect(unread.held == UnreadBytes.limit)
    }

    /// A reader cancelled while it waits drops what is held and runs the hook.
    @Test func aCancelledReaderIsGone() async throws {
        let gone = Mutex(false)
        unread.whenReaderGone { gone.withLock { $0 = true } }
        let stream = unread.stream()
        let reader = Task {
            for try await _ in stream {}
        }
        try await Task.sleep(for: .milliseconds(100))
        reader.cancel()
        try await reader.valueWithin()
        #expect(await eventually { gone.withLock { $0 } })
        #expect(unread.append([1]))
        #expect(unread.held == 0)
    }
}
