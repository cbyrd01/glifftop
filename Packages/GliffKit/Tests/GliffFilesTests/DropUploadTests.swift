import Foundation
import GliffSFTP
import GliffTestSupport
import GliffTransport
import Testing

@testable import GliffFiles

/// A drop onto the picture: an upload to the host's Downloads, found as the batch runs, and
/// the line a session window shows for it.
@Suite struct DropUploadTests {
    let source: TemporaryFolder
    let locale = Locale(identifier: "en_US")

    init() throws { source = try TemporaryFolder() }

    /// The folders command naming `downloads` as xdg's Downloads.
    static func folders(downloads: String) -> PeerTransport {
        let output = Array("HOME\t/home/person\0DOWNLOAD\t\(downloads)\0".utf8)
        return PeerTransport {
            let peer = ScriptedSFTPPeer(version: nil)
            peer.send(output)
            peer.end()
            return peer
        }
    }

    /// Drops files named `names` of `size` bytes each onto `peer`'s host.
    func drop(_ names: [String], size: Int = 100, on peer: UploadPeer) async throws -> TransferBatch {
        let connection = peer.connection
        let files = HostFiles.testing(
            files: PeerTransport { connection },
            commands: Self.folders(downloads: "/home/person/Téléchargements"))
        var urls: [URL] = []
        for name in names {
            let file = try source.file(name)
            try Data(count: size).write(to: file)
            urls.append(file)
        }
        return await files.enqueue(.uploadToDownloads(urls), asker: nil)
    }

    @Test func aDropGoesToTheFolderTheHostCallsDownloads() async throws {
        defer { source.remove() }
        let peer = UploadPeer()
        let batch = try await drop(["report.pdf"], on: peer)
        #expect(await ends(batch))
        #expect(batch.progress.counts.state == .finished)
        let opened = peer.connection.requests.filter { $0.type == .open }.map(UploadPeer.path)
        #expect(
            opened.count == 1 && opened[0].hasPrefix("/home/person/Téléchargements/.report.pdf.glifftop-"))
        let line = try #require(batch.line(host: "omarchy", locale: locale))
        #expect(
            line
                == TransferLine(
                    text: "\"report.pdf\" copied to Téléchargements on omarchy", action: .showInFiles))
    }

    @Test func aRunningDropSaysHowFarItHasCome() async throws {
        defer { source.remove() }
        let peer = UploadPeer()
        peer.holdWrites(true)
        let batch = try await drop(["a.bin", "b.bin", "c.bin"], size: 400_000, on: peer)
        #expect(await eventually { !peer.held.isEmpty })
        let line = try #require(batch.line(host: "omarchy", locale: locale))
        #expect(line.action == .cancel)
        #expect(line.text.hasPrefix("Copying 3 items to Téléchargements on omarchy · "))
        #expect(line.text.hasSuffix(" of 1.2 MB"))
        peer.holdWrites(false)
        peer.answerHeld()
        #expect(await ends(batch))
        #expect(
            batch.line(host: "omarchy", locale: locale)
                == TransferLine(text: "3 items copied to Téléchargements on omarchy", action: .showInFiles))
    }

    /// The item the host refused is named, with the reason in a few words.
    @Test func aFailedDropNamesTheItem() async throws {
        defer { source.remove() }
        let batch = try await drop(["a.txt", "report.pdf"], on: UploadPeer(refusing: "report.pdf"))
        #expect(await ends(batch))
        #expect(
            batch.line(host: "omarchy", locale: locale)
                == TransferLine(
                    text: "Couldn't copy \"report.pdf\": permission denied on omarchy", action: .tryAgain))
    }
}
