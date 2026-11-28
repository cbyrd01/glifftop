import Foundation

/// Why a private file (the approval key, a macro log) can't be used. The cases name no path.
public enum MacroFileError: Error, Equatable, Sendable {
    /// The folder is a link, not a folder, not this person's, or can't be made private.
    case unusableFolder
    /// The file's name is a symbolic link.
    case linked
    /// Something other than a plain file holds the name.
    case notAFile
    /// The file isn't this person's.
    case notOurs
    /// Another person may read or write the file.
    case tooOpen
    /// The file isn't the size it should be.
    case wrongSize
    /// The file couldn't be read, or a new one written.
    case failed
}

/// The file rules the key and the log share: private folders, files opened without following a
/// link, and nothing another person owns or may read.
enum PrivateFiles {
    /// Makes `path` a folder only this person may use: made 0700 when absent, narrowed to 0700
    /// when this person's. False when it is a link, not a folder, another's, or can't be made.
    static func prepareFolder(_ path: String) -> Bool {
        if mkdir(path, 0o700) != 0, errno != EEXIST { return false }
        guard let mode = ownFolderMode(path) else { return false }
        return mode & 0o077 == 0 || chmod(path, 0o700) == 0
    }

    /// Whether `path` is already a folder only this person may use; it changes nothing.
    static func isPrivateFolder(_ path: String) -> Bool {
        ownFolderMode(path).map { $0 & 0o077 == 0 } ?? false
    }

    /// The mode of the folder at `path`; nil when it is a link, not a folder, or another's.
    private static func ownFolderMode(_ path: String) -> mode_t? {
        var info = stat()
        guard lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR, info.st_uid == geteuid() else {
            return nil
        }
        return info.st_mode
    }

    /// Opens `path` to read, without following a link, as a plain file of this person's that no
    /// one else may read or write: its handle (closed when released) and size, or nil when there
    /// is no file.
    private static func openPrivate(_ path: String) throws(MacroFileError) -> (file: FileHandle, size: Int)? {
        let descriptor = open(path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard descriptor >= 0 else {
            switch errno {
            case ENOENT: return nil
            case ELOOP: throw .linked
            default: throw .failed
            }
        }
        let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        var info = stat()
        guard fstat(descriptor, &info) == 0 else { throw .failed }
        guard info.st_mode & S_IFMT == S_IFREG else { throw .notAFile }
        guard info.st_uid == geteuid() else { throw .notOurs }
        guard info.st_mode & 0o077 == 0 else { throw .tooOpen }
        return (file, Int(info.st_size))
    }

    /// The bytes of the private file at `path` (as `openPrivate` takes one), nil when there is
    /// none; `.wrongSize` past `maxBytes`.
    static func read(_ path: String, maxBytes: Int) throws(MacroFileError) -> [UInt8]? {
        guard let opened = try openPrivate(path) else { return nil }
        guard opened.size <= maxBytes else { throw .wrongSize }
        do {
            return Array(try opened.file.read(upToCount: opened.size) ?? Data())
        } catch {
            throw .failed
        }
    }

    /// Whether `path` is a private file that may be read (as `openPrivate` takes one).
    static func exists(_ path: String) -> Bool {
        (try? openPrivate(path)) != nil
    }

    /// Deletes the name `path` (a link there, never what it names); nothing when there is none.
    static func remove(_ path: String) throws(MacroFileError) {
        if unlink(path) != 0, errno != ENOENT { throw .failed }
    }

    /// Whether `name` is one of the temporary files `create` and `replace` write, which a crash
    /// can leave.
    static func isTemporary(_ name: String) -> Bool {
        name.hasPrefix(".") && name.hasSuffix(temporarySuffix)
    }

    private static let temporarySuffix = ".tmp"

    /// Gives `path` a 0600 file of `bytes`, only once they are on disk, and never over a name
    /// already held (a link among them): false then, with nothing changed.
    static func create(_ path: String, _ bytes: [UInt8]) throws(MacroFileError) -> Bool {
        let temporary = try written(beside: path, bytes)
        defer { unlink(temporary) }
        guard link(temporary, path) == 0 else {
            if errno == EEXIST { return false }
            throw .failed
        }
        return true
    }

    /// Puts a 0600 file of `bytes` at `path`, once they are on disk, in place of whatever held
    /// the name; a link there is replaced, never followed.
    static func replace(_ path: String, _ bytes: [UInt8]) throws(MacroFileError) {
        let temporary = try written(beside: path, bytes)
        guard rename(temporary, path) == 0 else {
            unlink(temporary)
            throw .failed
        }
    }

    /// A new 0600 file of `bytes`, written and synced, under a temporary name in `path`'s folder
    /// (`.<uuid>.tmp`).
    private static func written(beside path: String, _ bytes: [UInt8]) throws(MacroFileError) -> String {
        let folder = (path as NSString).deletingLastPathComponent
        let temporary = (folder as NSString).appendingPathComponent(".\(UUID().uuidString)\(temporarySuffix)")
        let descriptor = open(temporary, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw .failed }
        let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        do {
            try file.write(contentsOf: bytes)
            try file.synchronize()
        } catch {
            unlink(temporary)
            throw .failed
        }
        return temporary
    }
}
