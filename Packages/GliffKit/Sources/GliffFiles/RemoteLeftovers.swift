import GliffSFTP

/// Removes a host's temporaries by their exact recorded names, never by a pattern: a file with
/// REMOVE; a folder, when LSTAT still finds a real directory there, with what it holds (REMOVE
/// for anything not a folder, so no link is followed), then RMDIR, at most
/// `TransferLimits.maxDepth` deep. Before a folder is listed and before each of its items, LSTAT
/// looks again at it and at every folder above it up to the temporary, all at once: an item's
/// path goes through theirs, so a link put in place of one would lead the removal elsewhere.
/// Then the link alone goes, while the folders above it are still folders, and nothing in it;
/// an emptied folder's RMDIR goes only while those above it are still folders.
/// One already gone counts as removed.
enum RemoteLeftovers {
    /// Removes each host-side entry, then forgets the ones removed in `ledger`.
    static func remove(_ entries: [LedgerEntry], on session: SFTPSession, ledger: TemporaryLedger) async {
        var removed: Set<LedgerEntry> = []
        for entry in entries {
            guard case .remote(_, let path, let isFolder) = entry,
                await remove(path, isFolder: isFolder, within: [], on: session)
            else { continue }
            removed.insert(entry)
        }
        await ledger.forget(all: removed)
    }

    /// Removes `path`, inside the folders `ancestors` (the temporary first); true when it is gone.
    private static func remove(
        _ path: RemotePath, isFolder: Bool, within ancestors: [RemotePath], on session: SFTPSession
    ) async -> Bool {
        if isFolder, ancestors.count < TransferLimits.maxDepth {
            let chain = ancestors + [path]
            do throws(FilesError) {
                guard try await areFolders(chain, on: session) else {
                    return await removeUnfollowed(path, within: ancestors, on: session)
                }
                for entry in try await RemoteListing.read(path, on: session).entries {
                    guard try await areFolders(chain, on: session) else {
                        return await removeUnfollowed(path, within: ancestors, on: session)
                    }
                    _ = await remove(
                        path.appending(entry.name), isFolder: entry.kind == .directory, within: chain,
                        on: session)
                }
                guard try await areFolders(ancestors, on: session) else { return false }
            } catch .noSuchFile {
                return true
            } catch {
                return false
            }
        }
        return await removeItem(path, isFolder: isFolder, on: session)
    }

    /// Removes `path` as a link (REMOVE doesn't follow one) while `ancestors` are still folders.
    private static func removeUnfollowed(
        _ path: RemotePath, within ancestors: [RemotePath], on session: SFTPSession
    ) async -> Bool {
        guard (try? await areFolders(ancestors, on: session)) == true else { return false }
        return await removeItem(path, isFolder: false, on: session)
    }

    /// Whether LSTAT finds each of `paths` a real directory, asked at once.
    private static func areFolders(_ paths: [RemotePath], on session: SFTPSession) async throws(FilesError)
        -> Bool
    {
        let answers = await withTaskGroup(of: Result<Bool, FilesError>.self) { group in
            for path in paths {
                group.addTask {
                    do throws(FilesError) {
                        return .success(try await session.lstat(path.raw).fileType == .directory)
                    } catch {
                        return .failure(error)
                    }
                }
            }
            return await group.reduce(into: []) { $0.append($1) }
        }
        if answers.contains(where: { (try? $0.get()) == false }) { return false }
        for answer in answers { _ = try answer.get() }
        return true
    }

    /// Removes one item by its exact path, a folder only when empty; true when it is gone.
    private static func removeItem(_ path: RemotePath, isFolder: Bool, on session: SFTPSession) async -> Bool
    {
        do {
            if isFolder { try await session.rmdir(path.raw) } else { try await session.remove(path.raw) }
            return true
        } catch .noSuchFile {
            return true
        } catch {
            return false
        }
    }
}
