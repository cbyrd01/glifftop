import Darwin
import Foundation
import Testing

@testable import GliffMacros

/// The log files: private folders and files, never followed through a link, rewritten whole,
/// and cleared on request.
@Suite struct MacroLogFileTests {
    private let root: TemporaryFolder
    private let folder: URL
    private let machine = UUID()
    private let date = try! Date.ISO8601FormatStyle().parse("2026-11-25T14:03:11Z")

    init() throws {
        root = try TemporaryFolder("macro-logs")
        folder = root.url.appending(path: "Glifftop/Macros")
    }

    private var logURL: URL { MacroLogFile(folder: folder).url(for: machine) }

    private func store(now: Date? = nil) -> MacroLogStore {
        let now = now ?? date
        return MacroLogStore(folder: folder, now: { now })
    }

    private func entry(_ output: String = "ok\n") -> MacroLogEntry {
        MacroLogEntry(
            moment: .ready, name: "Layout", reconnecting: false,
            run: MacroRun(result: .exited(0), duration: .seconds(1), output: Array(output.utf8)))
    }

    private func text() throws -> String { try String(contentsOf: logURL, encoding: .utf8) }

    private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    private func inode(_ url: URL) -> ino_t {
        var info = stat()
        lstat(url.path, &info)
        return info.st_ino
    }

    /// The store dates an entry when it takes it, and its file is known at once, queued writes
    /// done first.
    @Test func appendWritesTheEntry() async throws {
        let store = store()
        store.append(entry(), machineID: machine)
        #expect(await store.url(machineID: machine) == logURL)
        #expect(try text() == MacroLog.format(entry(), at: date))
        #expect(await store.url(machineID: UUID()) == nil)
    }

    @Test func modesAre0700And0600() async throws {
        let store = store()
        store.append(entry(), machineID: machine)
        await store.flush()
        #expect(TemporaryFolder.mode(folder.path) == 0o700)
        #expect(TemporaryFolder.mode(folder.deletingLastPathComponent().path) == 0o700)
        #expect(TemporaryFolder.mode(logURL.path) == 0o600)
    }

    @Test func flushWaitsForQueuedWrites() async throws {
        let store = store()
        for index in 0..<20 { store.append(entry("\(index)\n"), machineID: machine) }
        await store.flush()
        #expect(MacroLog.parse(try text()).count == 20)
        #expect(try text().hasSuffix("  19\n"))
    }

    @Test func aFileTrimmedEmptyIsDeleted() async throws {
        let first = store()
        first.append(entry(), machineID: machine)
        await first.flush()
        #expect(exists(logURL))
        let later = store(now: date.addingTimeInterval(8 * 24 * 60 * 60))
        later.trimAll()
        await later.flush()
        #expect(!exists(logURL))
    }

    /// Trimming a log that keeps every run leaves its file as it is.
    @Test func trimAllLeavesAKeptLogAlone() async throws {
        let first = store()
        first.append(entry(), machineID: machine)
        await first.flush()
        let before = inode(logURL)
        let later = store(now: date.addingTimeInterval(60))
        later.trimAll()
        await later.flush()
        #expect(inode(logURL) == before)
    }

    /// One log that can't be read stops no other machine's trimming.
    @Test func trimAllGoesOnPastAnUnusableLog() async throws {
        let first = store()
        let others = (0..<10).map { _ in UUID() }
        for id in [machine] + others { first.append(entry(), machineID: id) }
        await first.flush()
        chmod(logURL.path, 0o644)
        let later = store(now: date.addingTimeInterval(8 * 24 * 60 * 60))
        later.trimAll()
        await later.flush()
        let file = MacroLogFile(folder: folder)
        #expect(others.allSatisfy { !exists(file.url(for: $0)) })
        #expect(exists(logURL))
    }

    /// A temporary file a crash left, and a log with no run in it, go at the launch's trim.
    @Test func trimAllRemovesLeftovers() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let leftover = folder.appending(path: ".\(UUID().uuidString).tmp")
        FileManager.default.createFile(atPath: leftover.path, contents: Data("old\n".utf8))
        FileManager.default.createFile(
            atPath: logURL.path, contents: Data("no header\n".utf8), attributes: [.posixPermissions: 0o600])
        let store = store()
        store.trimAll()
        await store.flush()
        #expect(!exists(leftover))
        #expect(!exists(logURL))
    }

    /// Asking for a log's file makes no folder.
    @Test func askingForALogChangesNothing() async throws {
        #expect(await store().url(machineID: machine) == nil)
        #expect(!exists(folder.deletingLastPathComponent()))
    }

    /// A log of 50 runs, each as large as formatting can make it, is still read.
    @Test func theLargestLogIsRead() {
        #expect(MacroLogFile.maxBytes >= MacroLog.keptRuns * MacroLog.largestRunBytes)
    }

    @Test func eachWriteTrims() async throws {
        let store = store()
        for index in 0..<55 { store.append(entry("\(index)\n"), machineID: machine) }
        await store.flush()
        let runs = MacroLog.parse(try text())
        #expect(runs.count == 50)
        #expect(runs.first?.text.hasSuffix("  5\n") == true)
    }

    @Test func aSymlinkedFileIsRefused() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let elsewhere = root.url.appending(path: "elsewhere.log")
        try Data("kept\n".utf8).write(to: elsewhere)
        try FileManager.default.createSymbolicLink(at: logURL, withDestinationURL: elsewhere)
        let store = store()
        store.append(entry(), machineID: machine)
        #expect(await store.url(machineID: machine) == nil)
        #expect(try String(contentsOf: elsewhere, encoding: .utf8) == "kept\n")
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: logURL.path) == elsewhere.path)
    }

    @Test func aSymlinkedFolderIsRefused() async throws {
        let real = root.url.appending(path: "Real")
        try FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(
            at: folder.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: folder, withDestinationURL: real)
        let store = store()
        store.append(entry(), machineID: machine)
        await store.flush()
        #expect(try FileManager.default.contentsOfDirectory(atPath: real.path).isEmpty)
    }

    @Test func aWiderFileIsNotRead() async throws {
        let store = store()
        store.append(entry("first\n"), machineID: machine)
        await store.flush()
        chmod(logURL.path, 0o644)
        store.append(entry("second\n"), machineID: machine)
        await store.flush()
        #expect(try text() == MacroLog.format(entry("first\n"), at: date))
    }

    @Test func clearDeletesOneMachinesFile() async throws {
        let other = UUID()
        let store = store()
        store.append(entry(), machineID: machine)
        store.append(entry(), machineID: other)
        store.clear(machineID: machine)
        #expect(await store.url(machineID: machine) == nil)
        #expect(await store.url(machineID: other) != nil)
    }

    @Test func clearAllEmptiesTheFolder() async throws {
        let store = store()
        store.append(entry(), machineID: machine)
        store.append(entry(), machineID: UUID())
        store.clearAll()
        await store.flush()
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }
}
