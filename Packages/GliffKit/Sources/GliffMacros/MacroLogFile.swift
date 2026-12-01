import Foundation

/// The log files: `<machine id>.log` in `folder` (the app's is `~/Library/Logs/Glifftop/Macros`),
/// one per machine.
///
/// - `folder` and its parent are made 0700, or narrowed to it when this person's; a link or
///   another's folder isn't used.
/// - Files are read with `O_NOFOLLOW` and must be this person's plain files, 0600 or narrower,
///   and at most `maxBytes`.
/// - A write replaces the file whole (`PrivateFiles.replace`), and a log left with no run is
///   deleted.
struct MacroLogFile: Sendable {
    let folder: URL
    /// `MacroLog.keptRuns` runs of the largest size, so a log the writes keep is always read.
    static let maxBytes = MacroLog.keptRuns * MacroLog.largestRunBytes
    private static let suffix = ".log"

    func url(for machineID: UUID) -> URL {
        folder.appending(path: machineID.uuidString + Self.suffix)
    }

    /// Whether machine `machineID` has a log file that may be read; it changes no folder.
    func exists(_ machineID: UUID) -> Bool {
        PrivateFiles.isPrivateFolder(folder.deletingLastPathComponent().path)
            && PrivateFiles.isPrivateFolder(folder.path) && PrivateFiles.exists(url(for: machineID).path)
    }

    /// The file's text, nil when there is none.
    func read(_ machineID: UUID) throws(MacroFileError) -> String? {
        try prepare()
        guard let bytes = try PrivateFiles.read(url(for: machineID).path, maxBytes: Self.maxBytes) else {
            return nil
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    /// Adds `text` to the file, trimmed to the runs `MacroLog.trim` keeps at `now`; with none
    /// kept, the file is deleted. A file that keeps every run is left as it is.
    func rewrite(adding text: String = "", for machineID: UUID, now: Date) throws(MacroFileError) {
        let stored = try read(machineID)
        let runs = MacroLog.parse((stored ?? "") + text)
        let kept = MacroLog.trim(runs, now: now)
        let path = url(for: machineID).path
        if kept.isEmpty {
            if stored != nil { try PrivateFiles.remove(path) }
        } else if !text.isEmpty || kept.count != runs.count {
            try PrivateFiles.replace(path, Array(kept.map(\.text).joined().utf8))
        }
    }

    /// Trims every log, as `rewrite` does, and deletes any temporary file a write left. A file
    /// that fails stops no other.
    func trimAll(now: Date) throws(MacroFileError) {
        try eachName { name throws(MacroFileError) in
            if PrivateFiles.isTemporary(name) {
                try PrivateFiles.remove(folder.appending(path: name).path)
            } else if name.hasSuffix(Self.suffix),
                let machineID = UUID(uuidString: String(name.dropLast(Self.suffix.count)))
            {
                try rewrite(for: machineID, now: now)
            }
        }
    }

    /// Deletes machine `machineID`'s log.
    func delete(_ machineID: UUID) throws(MacroFileError) {
        try prepare()
        try PrivateFiles.remove(url(for: machineID).path)
    }

    /// Deletes every log file, and any temporary file a write left.
    func deleteAll() throws(MacroFileError) {
        try eachName { name throws(MacroFileError) in
            if name.hasSuffix(Self.suffix) || PrivateFiles.isTemporary(name) {
                try PrivateFiles.remove(folder.appending(path: name).path)
            }
        }
    }

    /// Calls `body` with each name in the folder, made private first, going on past a failure;
    /// the first failure is thrown at the end.
    private func eachName(_ body: (String) throws(MacroFileError) -> Void) throws(MacroFileError) {
        try prepare()
        var failure: MacroFileError?
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] {
            do throws(MacroFileError) {
                try body(name)
            } catch {
                failure = failure ?? error
            }
        }
        if let failure { throw failure }
    }

    private func prepare() throws(MacroFileError) {
        guard PrivateFiles.prepareFolder(folder.deletingLastPathComponent().path),
            PrivateFiles.prepareFolder(folder.path)
        else { throw .unusableFolder }
    }
}
