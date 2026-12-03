import Foundation
import Testing

@testable import GliffFiles

/// The ledger's file holds hosts and paths, so only its owner may read it or its folder.
@Suite struct FileLedgerStoreTests {
    static let entries = [LedgerEntry.local(path: "/Users/person/Downloads/.a.glifftop-0000abcd")]

    static func mode(_ url: URL) -> mode_t { TemporaryFolder.status(url).st_mode & 0o777 }

    static func setMode(_ url: URL, _ mode: Int) throws {
        try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path)
    }

    /// `url`, last changed an hour ago.
    static func old(_ url: URL) throws -> URL {
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: -3600)], ofItemAtPath: url.path)
        return url
    }

    /// A save makes the folder it needs, whether or not the ledger was loaded first.
    @Test func aNewLedgerIsTheOwnersOnly() throws {
        let folder = try TemporaryFolder()
        defer { folder.remove() }
        let own = folder.url.appending(path: "Glifftop", directoryHint: .isDirectory)
        let file = own.appending(path: "transfers.json")
        let store = FileLedgerStore(url: file)

        try store.save(Self.entries)
        #expect(Self.mode(own) == 0o700)
        #expect(Self.mode(file) == 0o600)
        #expect(store.load() == Self.entries)
    }

    /// A folder and file others may read are narrowed as they load.
    @Test func aWiderLedgerIsNarrowed() throws {
        let folder = try TemporaryFolder()
        defer { folder.remove() }
        let file = try folder.file(
            "Glifftop/transfers.json", String(decoding: JSONEncoder().encode(Self.entries), as: UTF8.self))
        let own = file.deletingLastPathComponent()
        try Self.setMode(own, 0o755)
        try Self.setMode(file, 0o644)

        #expect(FileLedgerStore(url: file).load() == Self.entries)
        #expect(Self.mode(own) == 0o700)
        #expect(Self.mode(file) == 0o600)
    }

    /// A save replaces a wider file with a private one.
    @Test func aSaveOverAWiderFileIsPrivate() throws {
        let folder = try TemporaryFolder()
        defer { folder.remove() }
        let file = try folder.file("transfers.json", "[]")
        try Self.setMode(file, 0o644)

        try FileLedgerStore(url: file).save(Self.entries)
        #expect(Self.mode(file) == 0o600)
    }

    /// A link at the ledger's name is never followed to narrow what it names.
    @Test func aLinkIsNotFollowed() throws {
        let folder = try TemporaryFolder()
        defer { folder.remove() }
        let target = try folder.file("elsewhere.json", "[]")
        try Self.setMode(target, 0o644)
        let own = folder.url.appending(path: "Glifftop", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: own, withIntermediateDirectories: false)
        let file = own.appending(path: "transfers.json")
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: target)

        _ = FileLedgerStore(url: file).load()
        #expect(Self.mode(target) == 0o644)
    }

    /// A link at the folder's name is never followed to narrow the folder it names; a save's
    /// leftover in it still goes.
    @Test func aLinkedFolderIsNotFollowed() throws {
        let folder = try TemporaryFolder()
        defer { folder.remove() }
        let target = folder.url.appending(path: "elsewhere", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: false)
        try Self.setMode(target, 0o755)
        let own = folder.url.appending(path: "Glifftop", directoryHint: .isDirectory)
        try FileManager.default.createSymbolicLink(at: own, withDestinationURL: target)

        let inside = try folder.file("elsewhere/transfers.json", "[]")
        try Self.setMode(inside, 0o644)
        let leftover = try Self.old(folder.file("elsewhere/.transfers.json.glifftop-0000abcd", "[]"))

        _ = FileLedgerStore(url: own.appending(path: "transfers.json")).load()
        #expect(Self.mode(target) == 0o755)
        #expect(Self.mode(inside) == 0o644)
        #expect(!FileManager.default.fileExists(atPath: leftover.path(percentEncoded: false)))
    }

    /// A save's temporary that a crash left is removed as the ledger loads. A look-alike stays,
    /// and so does one made in the last minute, which another copy of the app may be saving.
    @Test func aSavesLeftoverIsRemoved() throws {
        let folder = try TemporaryFolder()
        defer { folder.remove() }
        let file = folder.url.appending(path: "transfers.json")
        let leftover = try Self.old(folder.file(".transfers.json.glifftop-0000abcd", "[]"))
        let kept = try [
            Self.old(folder.file(".notes.glifftop-0000abcd", "keep")),
            Self.old(folder.file(".transfers.json.glifftop-0000CAFE", "keep")),
            folder.file(".transfers.json.glifftop-0000beef", "[]"),
        ]

        _ = FileLedgerStore(url: file).load()
        #expect(!FileManager.default.fileExists(atPath: leftover.path(percentEncoded: false)))
        for url in kept { #expect(FileManager.default.fileExists(atPath: url.path(percentEncoded: false))) }
    }

    /// A ledger that can't be saved says why, as a failure on this Mac.
    @Test func aRefusedSaveSaysWhy() async throws {
        let folder = try TemporaryFolder()
        defer { folder.remove() }
        try Self.setMode(folder.url, 0o500)
        defer { try? Self.setMode(folder.url, 0o700) }
        let ledger = TemporaryLedger(
            store: FileLedgerStore(url: folder.url.appending(path: "transfers.json")))

        await #expect(throws: FilesError.local(.permissionDenied)) {
            try await ledger.record(.local(path: "/Users/person/Downloads/.a.glifftop-0000abcd"))
        }
    }
}
