/// The Files window's changes to a host folder: New Folder and Rename. Neither ever replaces
/// an item: Delete, Move and Duplicate aren't offered.
public enum FolderActions {
    /// Makes "untitled folder" in `folder`, else the first free "untitled folder 2"…: MKDIR,
    /// and after a FAILURE an LSTAT, counting up only while the name is taken (as an upload's
    /// Keep Both does). The new folder's path.
    public static func newFolder(in folder: RemotePath, on session: SFTPSession) async throws(FilesError)
        -> RemotePath
    {
        let free = try await NameClash.nextFree("untitled folder", isFolder: true) {
            (candidate: String) async throws(FilesError) -> Bool in
            guard let name = RemoteName(uploading: candidate) else { throw .failure }
            let path = folder.appending(name)
            do throws(FilesError) {
                try await session.mkdir(path.raw)
            } catch .failure {
                guard try await session.existing(path.raw) != nil else { throw .failure }
                return true
            }
            return false
        }
        guard let free, let name = RemoteName(uploading: free) else { throw .failure }
        return folder.appending(name)
    }

    /// Renames the item at `path` to `name` in the same folder. A name the host can't take
    /// fails `.badName`, and a taken one `.nameTaken`: looked up first (sftp-server checks a
    /// folder's target with `stat`, which follows a link, so a link that leads nowhere would be
    /// replaced) and after a FAILURE (plain RENAME never replaces). The new path.
    public static func rename(_ path: RemotePath, to name: String, on session: SFTPSession)
        async throws(FilesError)
        -> RemotePath
    {
        guard let newName = RemoteName(uploading: name) else { throw .badName }
        let target = path.parent.appending(newName)
        guard target != path else { return path }
        if try await session.existing(target.raw) != nil { throw .nameTaken }
        do throws(FilesError) {
            try await session.rename(from: path.raw, to: target.raw)
        } catch .failure {
            throw try await session.existing(target.raw) != nil ? .nameTaken : .failure
        }
        return target
    }
}
