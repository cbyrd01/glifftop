import Foundation
import GliffSFTP
import GliffTestSupport
import GliffTransport
import Synchronization
import Testing

@testable import GliffFiles

/// Tries that fail, are tried again, or are cancelled before the channel opens.
@Suite struct TransferRetryTests {
    let source: TemporaryFolder

    init() throws { source = try TemporaryFolder() }

    /// Files of 100 bytes named `names` in the source folder.
    func files(_ names: [String]) throws -> [URL] {
        try names.map { try source.file($0, String(repeating: "x", count: 100)) }
    }

    /// A try that fails before it begins finishes nothing: the next starts where the first
    /// stopped.
    @Test func aTryThatFailsBeforeItBeginsSkipsNothing() async throws {
        defer { source.remove() }
        let urls = try files(["a.bin", "b.bin", "c.bin"])
        let last = UploadPeer()
        let files = HostFiles.testing(
            files: PeerTransport(numbered: { number async throws(TransportError) in
                switch number {
                case 1: return UploadPeer(refusing: "b.bin").connection
                case 2: throw .exited(status: 255, failure: .sharedConnectionLost)
                default: return last.connection
                }
            }))
        let batch = await files.enqueue(.upload(urls, to: .downloads, clash: .keepBoth), asker: nil)
        #expect(await ends(batch))
        #expect(batch.progress.counts.state == .failed(.permissionDenied))
        await files.retry(batch.id, asker: nil)
        #expect(await eventually { batch.progress.counts.state == .failed(.connectionLost) })
        await files.retry(batch.id, asker: nil)
        #expect(await eventually { batch.progress.counts.state == .finished })
        let opened = last.connection.requests.filter { $0.type == .open }.map(UploadPeer.path)
        #expect(opened.count == 2 && opened[0].contains(".b.bin.") && opened[1].contains(".c.bin."))
    }

    /// Only a failed batch is tried again: a second Try Again while the first is queued, or one
    /// on a finished batch, is refused.
    @Test func onlyAFailedBatchIsTriedAgain() async throws {
        defer { source.remove() }
        let urls = try files(["a.bin"])
        let files = HostFiles.testing(
            files: PeerTransport(numbered: { number async throws(TransportError) in
                switch number {
                case 1: throw .exited(status: 255, failure: .sharedConnectionLost)
                default: return UploadPeer().connection
                }
            }))
        let batch = await files.enqueue(.upload(urls, to: .downloads, clash: .keepBoth), asker: nil)
        #expect(await ends(batch))
        let first = await files.retry(batch.id, asker: nil)
        let second = await files.retry(batch.id, asker: nil)
        #expect(first && !second)
        #expect(await eventually { batch.progress.counts.state == .finished })
        #expect(await !files.retry(batch.id, asker: nil))
    }

    /// A link lost after the host carried out a commit's RENAME, before its reply: the next try
    /// finds the temporary gone, so the item counts as done and isn't copied again.
    @Test func aCommitWhoseReplyWasLostIsNotCopiedAgain() async throws {
        let (first, last) = (UploadPeer(silentOn: .rename), UploadPeer())
        let batch = try await commitCutOff(first: first, last: last)
        let opened = last.connection.requests.filter { $0.type == .open }.map(UploadPeer.path)
        #expect(opened.count == 1 && opened[0].contains("/.b.bin."))
        #expect(batch.progress.counts.state == .finished)
    }

    /// The same, the RENAME never carried out: the temporary is still there, so the next try
    /// removes it and copies the item again.
    @Test func aCommitNeverCarriedOutIsCopiedAgain() async throws {
        let (first, last) = (UploadPeer(silentOn: .rename), UploadPeer(found: "/.a.bin."))
        let batch = try await commitCutOff(first: first, last: last)
        let opened = last.connection.requests.filter { $0.type == .open }.map(UploadPeer.path)
        #expect(opened.count == 2 && opened[0].contains("/.a.bin.") && opened[1].contains("/.b.bin."))
        let removed = last.connection.requests.filter { $0.type == .remove }.map(UploadPeer.path)
        #expect(removed.count == 1 && removed[0].contains("/.a.bin."))
        #expect(batch.progress.counts.state == .finished)
    }

    /// A batch with a cut-off RENAME cancelled on its next try is never tried again: the next
    /// leftover pass takes its temporary.
    @Test func aCutOffTemporaryOfACancelledBatchIsALeftover() async throws {
        defer { source.remove() }
        let (gate, open) = AsyncStream<Void>.makeStream()
        defer { open.finish() }
        let (first, last) = (UploadPeer(silentOn: .rename), UploadPeer(found: "/.a.bin."))
        let files = HostFiles.testing(
            files: PeerTransport(numbered: { number async throws(TransportError) in
                switch number {
                case 1: return first.connection
                case 2:
                    for await _ in gate {}
                    throw .cancelled
                default: return last.connection
                }
            }))
        let batch = await files.enqueue(
            .upload(try self.files(["a.bin"]), to: .downloads, clash: .keepBoth), asker: nil)
        #expect(await eventually { first.connection.requests.contains { $0.type == .rename } })
        first.connection.fail(.exited(status: 255, failure: .sharedConnectionLost))
        #expect(await ends(batch))
        await files.retry(batch.id, asker: nil)
        #expect(await eventually { batch.progress.counts.state == .running })
        await files.cancel(batch.id)
        #expect(await ends(batch))
        let next = await files.enqueue(
            .upload(try self.files(["c.bin"]), to: .downloads, clash: .keepBoth), asker: nil)
        #expect(await ends(next))
        let removed = last.connection.requests.filter { $0.type == .remove }.map(UploadPeer.path)
        #expect(removed.contains { $0.contains("/.a.bin.") })
    }

    /// Uploads a.bin and b.bin, `first` cut as a's RENAME goes, then tries again on `last`.
    private func commitCutOff(first: UploadPeer, last: UploadPeer) async throws -> TransferBatch {
        defer { source.remove() }
        let urls = try files(["a.bin", "b.bin"])
        let files = HostFiles.testing(
            files: PeerTransport(numbered: { number async throws(TransportError) in
                number == 1 ? first.connection : last.connection
            }))
        let batch = await files.enqueue(.upload(urls, to: .downloads, clash: .keepBoth), asker: nil)
        #expect(await eventually { first.connection.requests.contains { $0.type == .rename } })
        first.connection.fail(.exited(status: 255, failure: .sharedConnectionLost))
        #expect(await ends(batch))
        #expect(batch.progress.counts.state == .failed(.connectionLost))
        await files.retry(batch.id, asker: nil)
        #expect(await ends(batch))
        return batch
    }

    /// A batch cancelled while its channel opens (a sign-in question up, a slow link) stops at
    /// once and lets the next run.
    @Test func cancelWhileTheChannelOpensStopsAtOnce() async throws {
        defer { source.remove() }
        let (gate, open) = AsyncStream<Void>.makeStream()
        defer { open.finish() }
        let files = HostFiles.testing(
            files: PeerTransport { () async throws(TransportError) in
                for await _ in gate {}
                throw .cancelled
            })
        let url = try source.file("report.pdf")
        try Data(count: 100).write(to: url)
        let batch = await files.enqueue(.upload([url], to: .downloads, clash: .keepBoth), asker: nil)
        #expect(await eventually { batch.progress.counts.state == .running })
        await files.cancel(batch.id)
        #expect(await ends(batch))
        #expect(batch.progress.counts.state == .cancelled)
        #expect(await !files.hasWork)
    }
}
