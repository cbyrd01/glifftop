public import Foundation

/// The approval key: 32 random bytes in `macro-approval.key` in `folder` (the app's is
/// `~/Library/Application Support/Glifftop`), made on first use.
///
/// - The folder is made 0700, or narrowed to it when it is this person's; a link or another's
///   folder isn't used.
/// - The file is written 0600 under a temporary name (`O_CREAT | O_EXCL | O_NOFOLLOW`), synced,
///   and linked into place, so the name never holds part of a key. It is read with
///   `O_NOFOLLOW`, and excluded from backups on each read, so a backup restored on another Mac
///   asks again.
/// - A file of another size, owner or a wider mode isn't used and isn't replaced: approvals then
///   ask, and a new key is made only when the file is absent.
public struct MacroApprovalKeyFile: Sendable {
    static let fileName = "macro-approval.key"
    static let keyBytes = 32

    public let folder: URL

    public init(folder: URL) { self.folder = folder }

    /// The key, made when there is no file. A wrong size is `.wrongSize`.
    public func key() throws(MacroFileError) -> [UInt8] {
        guard PrivateFiles.prepareFolder(folder.path) else { throw .unusableFolder }
        let path = folder.appending(path: Self.fileName).path
        if let key = try existingKey(at: path) { return key }
        try makeKey(at: path)
        // Made here or by a racing caller: either way, the file now on disk is the key.
        guard let key = try existingKey(at: path) else { throw .failed }
        return key
    }

    /// The key at `path`, nil when there is no file. It is excluded from backups again on
    /// each read, in case that was lost or never set.
    private func existingKey(at path: String) throws(MacroFileError) -> [UInt8]? {
        guard let opened = try PrivateFiles.openPrivate(path) else { return nil }
        guard opened.size == Self.keyBytes else { throw .wrongSize }
        guard let key = try? opened.file.read(upToCount: Self.keyBytes), key.count == Self.keyBytes else {
            throw .failed
        }
        var url = URL(filePath: path)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
        return Array(key)
    }

    /// Writes a new key at `path`, unless a file appeared there meanwhile.
    private func makeKey(at path: String) throws(MacroFileError) {
        var generator = SystemRandomNumberGenerator()
        let key: [UInt8] = (0..<Self.keyBytes).map { _ in generator.next() }
        _ = try PrivateFiles.create(path, key)
    }
}
