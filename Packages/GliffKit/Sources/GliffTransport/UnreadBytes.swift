import Synchronization
import os

/// Bytes passed on to a reader that hasn't taken them yet, at most `limit` of them: a chunk past
/// that is refused, and its producer ends the connection with `fellBehind`, so a reader that
/// falls behind (or stops) costs a bounded amount of memory and never holds the producer back.
/// The limit stops runaway output, not a stream's own flow: sftp keeps 2 MiB in flight, and
/// gliff-server about twice the link's bandwidth-delay product (25 MB at 1 Gbit/s over 100 ms).
///
/// `stream()` is the reader's side. Once it is done with it (the stream ended, or its reader
/// was cancelled while asking for the next chunk), what is held is dropped, later chunks are
/// too, and the `whenReaderGone` hook runs; `finish` lets go of that hook.
final class UnreadBytes: Sendable {
    /// The most held for the reader.
    static let limit = 128 << 20
    /// Chunks smaller than this are merged into the last one held, so tiny writes can't make
    /// the chunks' own overhead outgrow `limit`.
    static let mergedSize = 64 << 10
    /// How a connection ends when its reader falls `limit` behind.
    static let fellBehind = TransportError.exited(
        status: 255, failure: .other("Glifftop fell too far behind reading from the host."))

    private typealias Reader = CheckedContinuation<[UInt8]?, any Error>

    private struct State {
        var chunks: [[UInt8]] = []
        /// The first chunk not yet taken; the ones before it are dropped in batches.
        var head = 0
        var held = 0
        /// The reader is gone: what is held is dropped, and every chunk after is refused.
        var gone = false
        /// What the reader gets once nothing is held: no chunk, or the error.
        var end: Result<[UInt8]?, any Error>?
        var reader: Reader?
    }

    private static let log = Logger(subsystem: "io.github.cbyrd01.Glifftop", category: "UnreadBytes")
    private let state = Mutex(State())
    private let readerGone = Mutex<(@Sendable () -> Void)?>(nil)

    /// Bytes held for the reader.
    var held: Int { state.withLock(\.held) }
    /// Chunks stored, taken ones not yet dropped included.
    var storedChunks: Int { state.withLock(\.chunks.count) }

    /// `action` runs once the reader is done with the stream.
    func whenReaderGone(_ action: @escaping @Sendable () -> Void) {
        readerGone.withLock { $0 = action }
    }

    /// Passes `bytes` on: false when they would go past `limit`, and they're refused. Once the
    /// reader is gone, or the end is set, they're dropped.
    func append(_ bytes: [UInt8]) -> Bool {
        let (taken, reader) = state.withLock { state -> (Bool, Reader?) in
            guard !state.gone, state.end == nil else { return (true, nil) }
            guard state.held + bytes.count <= Self.limit else { return (false, nil) }
            if let reader = state.reader.take() { return (true, reader) }
            // Not bound to a name first: a second reference would make `+=` copy the chunk.
            if state.chunks.count > state.head,
                state.chunks[state.chunks.count - 1].count + bytes.count <= Self.mergedSize
            {
                state.chunks[state.chunks.count - 1] += bytes
            } else {
                state.chunks.append(bytes)
            }
            state.held += bytes.count
            return (true, nil)
        }
        reader?.resume(returning: bytes)
        if !taken { Self.log.error("the reader fell \(Self.limit) bytes behind; its connection ends") }
        return taken
    }

    /// Ends the bytes after those held: cleanly, or with `error`. Only the first end counts. The
    /// producer has ended, so the `whenReaderGone` hook is let go, and what it holds with it.
    func finish(throwing error: (any Error)? = nil) {
        let end: Result<[UInt8]?, any Error> = error.map { .failure($0) } ?? .success(nil)
        let reader = state.withLock { state -> Reader? in
            guard state.end == nil else { return nil }
            guard let reader = state.reader.take() else {
                state.end = end
                return nil
            }
            // That reader gets the end now: later ones get no more.
            state.end = .success(nil)
            return reader
        }
        readerGone.withLock { $0 = nil }
        reader?.resume(with: end)
    }

    /// The reader's side: each chunk in turn, then the end, once.
    func stream() -> AsyncThrowingStream<[UInt8], any Error> {
        let ending = Ending(self)
        // The closure, and `ending` with it, is released at the stream's end, at a cancel while
        // its reader asks for the next chunk, or with the stream.
        return AsyncThrowingStream(unfolding: { try await ending.unread.next() })
    }

    /// The reader is gone: drops what is held, refuses what comes, and runs the hook once.
    private func forget() {
        let reader = state.withLock { state in
            state.gone = true
            (state.chunks, state.head, state.held) = ([], 0, 0)
            return state.reader.take()
        }
        reader?.resume(returning: nil)
        readerGone.withLock { $0.take() }?()
    }

    /// The next chunk, waiting for one; nil at the end, after it, or once the reader is gone.
    private func next() async throws -> [UInt8]? {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (reader: Reader) in
                state.withLock { take(&$0, for: reader) }.map { reader.resume(with: $0) }
            }
        } onCancel: {
            // Under the lock `take` checks, so a cancel can't slip in before the reader waits.
            forget()
        }
    }

    /// The answer for `reader` now, or nil when it waits.
    private func take(_ state: inout State, for reader: Reader) -> Result<[UInt8]?, any Error>? {
        guard !state.gone else { return .success(nil) }
        guard state.head < state.chunks.count else {
            guard let end = state.end else {
                precondition(state.reader == nil, "two readers of one stream at once")
                state.reader = reader
                return nil
            }
            state.end = .success(nil)
            return end
        }
        let chunk = state.chunks[state.head]
        state.head += 1
        state.held -= chunk.count
        if state.head * 2 >= state.chunks.count {
            state.chunks.removeFirst(state.head)
            state.head = 0
        }
        return .success(chunk)
    }

    /// Forgets the bytes when the stream lets it go.
    private final class Ending: Sendable {
        let unread: UnreadBytes

        init(_ unread: UnreadBytes) { self.unread = unread }

        deinit { unread.forget() }
    }
}
