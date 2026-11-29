import GliffSFTP
import Testing

@testable import GliffFiles

@Suite struct RemoteEntryTests {
    func entry(_ mode: UInt32, target: SFTPFileType? = nil) -> RemoteEntry {
        var entry = RemoteEntry(
            name: RemoteName(uploading: "item")!, attributes: SFTPAttributes(permissions: mode | 0o644))
        entry.linkTarget = target
        return entry
    }

    /// A link is shown as what it points to; one not looked up, or leading nowhere, stays a link.
    @Test func aLinkIsShownAsItsTarget() {
        #expect(entry(0o120000, target: .directory).shownKind == .directory)
        #expect(entry(0o120000, target: .regular).shownKind == .regular)
        #expect(entry(0o120000).shownKind == .link)
        #expect(entry(0o100000).shownKind == .regular)
        #expect(
            RemoteEntry(name: RemoteName(uploading: "x")!, attributes: SFTPAttributes()).shownKind == .unknown
        )
    }

    /// Only files and folders (a link's by its target) download; a FIFO, socket or device is
    /// special.
    @Test func onlyFilesAndFoldersDownload() {
        #expect(entry(0o100000).canDownload)
        #expect(entry(0o040000).canDownload)
        #expect(entry(0o120000, target: .directory).canDownload)
        #expect(!entry(0o120000).canDownload)
        for mode: UInt32 in [0o010000, 0o140000, 0o020000, 0o060000] {
            #expect(!entry(mode).canDownload)
            #expect(entry(mode).isSpecial)
        }
        #expect(!entry(0o100000).isSpecial)
        #expect(!entry(0o120000).isSpecial)
    }
}
