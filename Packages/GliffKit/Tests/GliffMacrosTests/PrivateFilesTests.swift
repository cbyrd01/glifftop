import Darwin
import Foundation
import Testing

@testable import GliffMacros

/// A private file gets its name only whole: written and synced under a temporary name, then
/// linked into place (never over a name already held) or renamed over one.
@Suite final class PrivateFilesTests {
    private let root: URL

    init() throws {
        root = FileManager.default.temporaryDirectory.appending(path: "private-files-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: root) }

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
        var info = stat()
        lstat(root.appending(path: "a").path, &info)
        #expect(info.st_mode & 0o777 == 0o600)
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
}
