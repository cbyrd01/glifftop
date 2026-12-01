import Darwin
import Foundation
import Testing

@testable import GliffMacros

/// The approval key: made once, private to this person and this Mac, and never followed
/// through a link or replaced when it looks wrong.
@Suite struct MacroApprovalKeyFileTests {
    private let temporary: TemporaryFolder
    private var root: URL { temporary.url }
    private let folder: URL
    private var keyPath: String { folder.appending(path: MacroApprovalKeyFile.fileName).path }

    init() throws {
        temporary = try TemporaryFolder("keyfile")
        folder = temporary.url.appending(path: "Glifftop")
    }

    private func mode(_ path: String) -> mode_t { TemporaryFolder.mode(path) }

    private func makeFolder() throws {
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }

    private func write(_ bytes: [UInt8], mode: mode_t) throws {
        try makeFolder()
        FileManager.default.createFile(
            atPath: keyPath, contents: Data(bytes), attributes: [.posixPermissions: mode])
    }

    private func keyError() -> MacroFileError? {
        do {
            _ = try MacroApprovalKeyFile(folder: folder).key()
            return nil
        } catch {
            return error
        }
    }

    @Test func aKeyIsMadeOnceWith32Bytes() throws {
        let first = try MacroApprovalKeyFile(folder: folder).key()
        let second = try MacroApprovalKeyFile(folder: folder).key()
        #expect(first.count == 32)
        #expect(first == second)
        #expect(try Array(Data(contentsOf: URL(filePath: keyPath))) == first)
    }

    @Test func twoMacsMakeDifferentKeys() throws {
        let other = root.appending(path: "Other")
        #expect(try MacroApprovalKeyFile(folder: folder).key() != MacroApprovalKeyFile(folder: other).key())
    }

    @Test func modesAre0700And0600() throws {
        _ = try MacroApprovalKeyFile(folder: folder).key()
        #expect(mode(folder.path) == 0o700)
        #expect(mode(keyPath) == 0o600)
    }

    @Test func anExistingFolderIsMadePrivate() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        chmod(folder.path, 0o755)
        _ = try MacroApprovalKeyFile(folder: folder).key()
        #expect(mode(folder.path) == 0o700)
    }

    private func excluded() throws -> Bool? {
        try URL(filePath: keyPath).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup
    }

    @Test func excludedFromBackup() throws {
        _ = try MacroApprovalKeyFile(folder: folder).key()
        #expect(try excluded() == true)
    }

    /// A key whose exclusion was lost (or never set) is excluded again when it is read.
    @Test func eachReadExcludesItFromBackupAgain() throws {
        try write(Array(repeating: 1, count: 32), mode: 0o600)
        #expect(try excluded() == false)
        _ = try MacroApprovalKeyFile(folder: folder).key()
        #expect(try excluded() == true)
    }

    /// The key gets its name only once its bytes are on disk, through a temporary file that is
    /// gone after.
    @Test func makingTheKeyLeavesOnlyTheKey() throws {
        _ = try MacroApprovalKeyFile(folder: folder).key()
        #expect(
            try FileManager.default.contentsOfDirectory(atPath: folder.path) == [
                MacroApprovalKeyFile.fileName
            ])
    }

    @Test func aSymlinkedKeyIsRefused() throws {
        let elsewhere = root.appending(path: "elsewhere.key")
        FileManager.default.createFile(
            atPath: elsewhere.path, contents: Data(repeating: 7, count: 32),
            attributes: [.posixPermissions: 0o600])
        try makeFolder()
        try FileManager.default.createSymbolicLink(atPath: keyPath, withDestinationPath: elsewhere.path)
        #expect(keyError() == .linked)
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: keyPath) == elsewhere.path)
    }

    @Test func aSymlinkedFolderIsRefused() throws {
        let real = root.appending(path: "Real")
        try FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
        chmod(real.path, 0o700)
        try FileManager.default.createSymbolicLink(at: folder, withDestinationURL: real)
        #expect(keyError() == .unusableFolder)
        #expect(try FileManager.default.contentsOfDirectory(atPath: real.path).isEmpty)
    }

    @Test func aFolderThatIsAFileIsRefused() throws {
        FileManager.default.createFile(atPath: folder.path, contents: Data())
        #expect(keyError() == .unusableFolder)
    }

    @Test(arguments: [0, 31, 33])
    func aWrongSizeIsRefusedAndKept(count: Int) throws {
        try write(Array(repeating: 1, count: count), mode: 0o600)
        #expect(keyError() == .wrongSize)
        #expect(try Data(contentsOf: URL(filePath: keyPath)).count == count)
    }

    @Test(arguments: [0o640, 0o604, 0o644, 0o666] as [mode_t])
    func aWiderModeIsRefused(mode: mode_t) throws {
        try write(Array(repeating: 1, count: 32), mode: mode)
        #expect(keyError() == .tooOpen)
        #expect(self.mode(keyPath) == mode)
    }

    @Test func aNarrowerModeIsUsed() throws {
        try write(Array(repeating: 1, count: 32), mode: 0o400)
        #expect(try MacroApprovalKeyFile(folder: folder).key() == Array(repeating: 1, count: 32))
    }

    @Test func aFolderInTheKeysPlaceIsRefused() throws {
        try FileManager.default.createDirectory(
            atPath: keyPath, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        #expect(keyError() == .notAFile)
    }
}
