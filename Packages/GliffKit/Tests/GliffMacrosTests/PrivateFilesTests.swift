import Darwin
import Foundation
import Testing

@testable import GliffMacros

/// A private file gets its name only whole: written and synced under a temporary name, then
/// linked into place (never over a name already held) or renamed over one.
@Suite struct PrivateFilesTests {
    private let temporary: TemporaryFolder
    private var root: URL { temporary.url }

    init() throws { temporary = try TemporaryFolder("private-files") }

    private func path(_ name: String) -> String { root.appending(path: name).path }

    private var names: [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: root.path).sorted()) ?? []
    }

    private func text(_ name: String) throws -> String {
        try String(contentsOf: root.appending(path: name), encoding: .utf8)
    }

    @Test func createMakesThePrivateFileAndNothingElse() throws {
        #expect(try PrivateFiles.create(root.appending(path: "a").path, Array("one".utf8)))
        #expect(names == ["a"])
        #expect(try text("a") == "one")
        #expect(TemporaryFolder.mode(path("a")) == 0o600)
    }

    @Test func createNeverReplacesANameAlreadyHeld() throws {
        try Data("kept".utf8).write(to: root.appending(path: "a"))
        try FileManager.default.createSymbolicLink(
            atPath: root.appending(path: "b").path, withDestinationPath: root.appending(path: "missing").path)
        #expect(try !PrivateFiles.create(root.appending(path: "a").path, Array("new".utf8)))
        #expect(try !PrivateFiles.create(root.appending(path: "b").path, Array("new".utf8)))
        #expect(try text("a") == "kept")
        #expect(names == ["a", "b"])
    }

    @Test func replaceSwapsTheNameNotALinksTarget() throws {
        try Data("kept".utf8).write(to: root.appending(path: "target"))
        try FileManager.default.createSymbolicLink(
            atPath: root.appending(path: "a").path, withDestinationPath: root.appending(path: "target").path)
        try PrivateFiles.replace(root.appending(path: "a").path, Array("new".utf8))
        #expect(try text("target") == "kept")
        #expect(try text("a") == "new")
        #expect(names == ["a", "target"])
    }

    @Test func readGivesThePrivateFilesBytes() throws {
        #expect(try PrivateFiles.read(path("absent"), maxBytes: 8) == nil)
        _ = try PrivateFiles.create(path("a"), Array("four".utf8))
        #expect(try PrivateFiles.read(path("a"), maxBytes: 8) == Array("four".utf8))
        #expect(throws: MacroFileError.wrongSize) { try PrivateFiles.read(path("a"), maxBytes: 3) }
        chmod(path("a"), 0o644)
        #expect(throws: MacroFileError.tooOpen) { try PrivateFiles.read(path("a"), maxBytes: 8) }
    }

    @Test func removeDeletesTheNameOnly() throws {
        try PrivateFiles.remove(path("absent"))
        try Data("kept".utf8).write(to: root.appending(path: "target"))
        try FileManager.default.createSymbolicLink(atPath: path("a"), withDestinationPath: path("target"))
        try PrivateFiles.remove(path("a"))
        #expect(names == ["target"])
    }

    @Test func temporaryNamesAreKnown() {
        #expect(PrivateFiles.isTemporary(".\(UUID().uuidString).tmp"))
        #expect(!PrivateFiles.isTemporary("\(UUID().uuidString).log"))
    }
}
