import Foundation
import Testing

@testable import GliffFiles

/// The one line a batch shows, before and after it runs.
@Suite struct TransferLineTests {
    let locale = Locale(identifier: "en_US")
    let mac = [URL(filePath: "/Users/person/a.txt"), URL(filePath: "/Users/person/b.txt")]

    func batch(_ request: TransferRequest, _ state: TransferState) -> TransferBatch {
        let batch = TransferBatch(request: request)
        batch.progress.set(state)
        return batch
    }

    @Test func aQueuedBatchWaits() {
        #expect(
            batch(.upload(mac, to: .downloads, clash: .keepBoth), .queued).line(
                host: "omarchy", locale: locale)
                == TransferLine(text: "Waiting to copy 2 items to Downloads on omarchy", action: .cancel))
        #expect(
            batch(.uploadToDownloads([mac[0]]), .queued).line(host: "omarchy", locale: locale)
                == TransferLine(text: "Waiting to copy \"a.txt\" to Downloads on omarchy", action: .cancel))
    }

    @Test func aCancelledBatchShowsNoLine() {
        #expect(batch(.uploadToDownloads(mac), .cancelled).line(host: "omarchy", locale: locale) == nil)
    }

    /// A failure that isn't one item's is its sentence alone.
    @Test func aLostLinkIsItsSentence() {
        #expect(
            batch(.uploadToDownloads(mac), .failed(.connectionLost)).line(host: "omarchy", locale: locale)
                == TransferLine(text: "The connection to omarchy was lost.", action: .tryAgain))
    }

    @Test func aDownloadSaysWhereFrom() throws {
        let path = try #require(RemotePath(absolute: Array("/home/person/report.pdf".utf8)))
        let request = TransferRequest.download([path], to: URL(filePath: "/Users/person/Downloads"))
        #expect(
            batch(request, .finished).line(host: "omarchy", locale: locale)
                == TransferLine(text: "\"report.pdf\" copied from omarchy to Downloads", action: .showInFiles)
        )
    }
}
