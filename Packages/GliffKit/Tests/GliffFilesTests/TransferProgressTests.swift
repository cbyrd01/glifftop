import Testing

@testable import GliffFiles

@Suite struct TransferProgressTests {
    /// A waiter is told the state a try ended in; a retry's queued and running states don't
    /// wake it, and one waiting on an ended batch returns at once.
    @Test func endedWaitsForTheTryToEnd() async {
        let progress = TransferProgress()
        let waiter = Task { await progress.ended() }
        progress.restart()
        progress.set(.queued)
        progress.set(.running)
        await Task.yield()
        progress.set(.failed(.timedOut))
        #expect(await waiter.value == .failed(.timedOut))
        #expect(await progress.ended() == .failed(.timedOut))
    }

    /// A cancelled waiter returns with the state as it stands, the batch still pending.
    @Test func aCancelledWaiterReturns() async {
        let progress = TransferProgress()
        let waiter = Task { await progress.ended() }
        waiter.cancel()
        #expect(await waiter.value == .queued)
        progress.set(.finished)
        #expect(await progress.ended() == .finished)
    }
}
