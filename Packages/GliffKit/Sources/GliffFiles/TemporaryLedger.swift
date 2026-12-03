public import Foundation

/// A temporary name a batch made, on this Mac (a path) or on a host (its exact path there).
public enum LedgerEntry: Codable, Hashable, Sendable {
    case local(path: String)
    case remote(host: String, path: RemotePath, isFolder: Bool)
}

/// Where the ledger lives between launches.
public protocol LedgerStore: Sendable {
    /// The entries saved; empty when there are none or they can't be read.
    func load() -> [LedgerEntry]
    func save(_ entries: [LedgerEntry]) throws
}

/// Every temporary name a batch makes, recorded before it is made and forgotten once it is
/// renamed in or removed, so a quit, a crash or a lost link leaves nothing behind for long:
/// leftovers are removed by their exact recorded names, never by a pattern. The entries hold
/// paths and are never logged. A batch records only its top-level temporaries (what it
/// puts inside one goes with it), so each saves the whole ledger.
public actor TemporaryLedger {
    private let store: any LedgerStore
    private var entries: [LedgerEntry]
    /// What was recorded before this launch: this Mac's leftovers. A batch running now owns the
    /// rest.
    private let earlier: Set<LedgerEntry>

    public init(store: any LedgerStore) {
        self.store = store
        entries = store.load()
        earlier = Set(entries)
    }

    /// Records `entry` before its name is made; a name that can't be recorded mustn't be made.
    public func record(_ entry: LedgerEntry) throws(FilesError) {
        do {
            try store.save(entries + [entry])
        } catch {
            throw .local(LocalFailure(error: error))
        }
        entries.append(entry)
    }

    /// Forgets `entry` once it is renamed in or removed.
    public func forget(_ entry: LedgerEntry) { forget(all: [entry]) }

    /// Forgets each of `gone`, saving once.
    public func forget(all gone: Set<LedgerEntry>) {
        let count = entries.count
        entries.removeAll { gone.contains($0) }
        if entries.count != count { try? store.save(entries) }
    }

    /// Removes this Mac's temporary at `url` with what it holds, then forgets it; one that can't
    /// be removed stays recorded, for the next launch.
    public func removeLocal(_ url: URL) {
        guard (try? FileManager.default.removeItem(at: url)) != nil else { return }
        forget(.local(path: url.path(percentEncoded: false)))
    }

    /// This Mac's temporaries recorded before this launch and not yet forgotten.
    public func localLeftovers() -> [String] {
        entries.compactMap { if case .local(let path) = $0, earlier.contains($0) { path } else { nil } }
    }

    /// Every temporary recorded for `host` and not yet forgotten, but those `kept`. A host's
    /// batches run one at a time, so outside a running try each is a leftover.
    public func remoteEntries(for host: String, except kept: Set<LedgerEntry> = []) -> [LedgerEntry] {
        entries.filter { if case .remote(host, _, _) = $0, !kept.contains($0) { true } else { false } }
    }

    /// Removes each recorded local temporary (a folder with what the batch put in it; a link
    /// is removed, never followed) and forgets it. One whose folder is missing (on a volume
    /// not mounted now) is kept for a later launch.
    public func removeLocalLeftovers() {
        let gone = Set(
            localLeftovers().filter { path in
                do {
                    try FileManager.default.removeItem(atPath: path)
                } catch CocoaError.fileNoSuchFile {
                    // Already gone, unless its folder is too.
                    return FileManager.default.fileExists(
                        atPath: URL(filePath: path).deletingLastPathComponent().path(percentEncoded: false))
                } catch {
                    return false
                }
                return true
            })
        guard !gone.isEmpty else { return }
        entries.removeAll { if case .local(let path) = $0 { gone.contains(path) } else { false } }
        try? store.save(entries)
    }
}

/// The ledger as a JSON file (the app's, in Application Support), written before a name is
/// made, which `UserDefaults` doesn't promise: a new 0600 file renamed over the old, so it
/// survives the app's quit or crash, not a power loss (the write isn't synced). It holds hosts
/// and paths, so its folder is 0700. An entry that can't be read is skipped, the rest kept.
public struct FileLedgerStore: LedgerStore {
    let url: URL

    public init(url: URL) { self.url = url }

    /// The entries saved. First, in a folder of this person's that isn't a link, narrows the
    /// folder and file to 0700 and 0600 when others may use them (never through a link); then
    /// removes a save's temporary that a crash left (`removeLeftovers`).
    public func load() -> [LedgerEntry] {
        let folder = url.deletingLastPathComponent()
        if Self.narrow(folder, to: 0o700, kind: S_IFDIR) { Self.narrow(url, to: 0o600, kind: S_IFREG) }
        removeLeftovers(in: folder)
        let entries = try? JSONDecoder().decode([Readable].self, from: Data(contentsOf: url))
        return entries?.compactMap(\.entry) ?? []
    }

    /// One entry, or nil when it can't be read.
    private struct Readable: Decodable {
        let entry: LedgerEntry?

        init(from decoder: any Decoder) { entry = try? LedgerEntry(from: decoder) }
    }

    /// Writes `entries`, making the folder (0700) when absent.
    public func save(_ entries: [LedgerEntry]) throws {
        let bytes = try JSONEncoder().encode(entries)
        let (folder, name) = (url.deletingLastPathComponent(), url.lastPathComponent)
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let temporary = LocalFiles.temporaryURL(in: folder, stem: name)
        // Made outside the `do`, so its `catch` never removes a name another save holds.
        let file = try LocalFiles.createTemporaryFile(at: temporary)
        do {
            try file.write(Array(bytes), at: 0)
            try LocalFiles.moveIn(temporary, as: name, replacing: true)
        } catch {
            unlink(LocalFiles.linkPath(temporary))
            throw error
        }
    }

    /// Removes each of a save's temporaries in `folder` (through a link too) that is this
    /// person's and last changed over a minute ago: a save takes far less, and a newer one may
    /// be another copy of the app's.
    private func removeLeftovers(in folder: URL) {
        let (names, stem) = ((try? LocalFiles.names(in: folder)) ?? [], url.lastPathComponent)
        let cutoff = time(nil) - 60
        for leftover in names where LocalFiles.isTemporaryName(leftover, stem: stem) {
            let item = folder.appending(path: leftover)
            guard let status = try? LocalFiles.status(item), status.st_mode & S_IFMT == S_IFREG,
                status.st_uid == geteuid(), status.st_mtimespec.tv_sec < cutoff
            else { continue }
            unlink(LocalFiles.linkPath(item))
        }
    }

    /// Sets `item`'s mode to `mode` when it is this person's `kind` (`S_IFDIR`, `S_IFREG`) and
    /// others may use it; a link is left alone. Whether `item` is this person's `kind`.
    @discardableResult
    private static func narrow(_ item: URL, to mode: mode_t, kind: mode_t) -> Bool {
        guard let status = try? LocalFiles.status(item), status.st_mode & S_IFMT == kind,
            status.st_uid == geteuid()
        else { return false }
        if status.st_mode & 0o077 != 0 {
            _ = fchmodat(AT_FDCWD, LocalFiles.linkPath(item), mode, AT_SYMLINK_NOFOLLOW)
        }
        return true
    }
}
