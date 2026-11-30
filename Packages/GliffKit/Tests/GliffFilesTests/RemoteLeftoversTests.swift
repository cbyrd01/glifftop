import GliffSFTP
import GliffTestSupport
import Synchronization
import Testing

@testable import GliffFiles

/// A temporary folder swapped for a link while it is being removed: nothing is removed through
/// the link.
@Suite struct RemoteLeftoversTests {
    static let temporary = "/home/person/Downloads/.photos.glifftop-0000000a"
    static let sub = temporary + "/sub"

    /// A peer whose temporary LSTATs as a folder `folderFor` times, then as a link; `sub` is a
    /// folder. The temporary lists `listing`, `sub` lists `a.txt`, each once, and anything else
    /// is OK.
    static func swappingPeer(folderFor: Int, listing: (name: String, mode: UInt32)) -> ScriptedSFTPPeer {
        let lstats = Mutex(0)
        let listed = Mutex(Set<String>())
        return ScriptedSFTPPeer { request in
            typealias B = SFTPBytes
            let path = UploadPeer.path(request)
            switch request.type {
            case .lstat where path == temporary:
                let count = lstats.withLock { count in
                    count += 1
                    return count
                }
                return B.attributes(request.id, mode: count <= folderFor ? 0o040700 : 0o120777)
            case .lstat where path == sub:
                return B.attributes(request.id, mode: 0o040700)
            case .opendir:
                return B.handle(request.id, Array(path.utf8))
            case .readdir:
                guard listed.withLock({ $0.insert(path).inserted }) else { return B.status(request.id, 1) }
                let (name, mode) = path == temporary ? listing : ("a.txt", 0o100644)
                return B.name(request.id, [B.string(name) + B.string("") + B.attributeFields(mode: mode)])
            default:
                return B.status(request.id, 0)
            }
        }
    }

    /// Removes the temporary as a recorded leftover folder; each REMOVE and RMDIR, in order.
    static func removeTemporary(_ peer: ScriptedSFTPPeer) async throws -> [String] {
        let session = try await SFTPSession.start(over: peer)
        let ledger = TemporaryLedger(store: MemoryLedgerStore())
        let path = try #require(RemotePath(absolute: Array(temporary.utf8)))
        let entry = LedgerEntry.remote(host: "omarchy", path: path, isFolder: true)
        try await ledger.record(entry)
        await RemoteLeftovers.remove([entry], on: session, ledger: ledger)
        await session.close()
        return peer.requests.filter { $0.type == .remove || $0.type == .rmdir }.map {
            "\($0.type == .remove ? "remove" : "rmdir") \(UploadPeer.path($0))"
        }
    }

    /// A leftover folder turned into a link after it was listed loses the link only.
    @Test func aFolderSwappedForALinkAfterItsListingLosesTheLinkOnly() async throws {
        let peer = Self.swappingPeer(folderFor: 1, listing: ("a.txt", 0o100644))
        #expect(try await Self.removeTemporary(peer) == ["remove \(Self.temporary)"])
    }

    /// The temporary turned into a link once a folder inside it is empty: that folder stays.
    @Test func anEmptiedFolderInsideATemporaryTurnedLinkIsKept() async throws {
        let peer = Self.swappingPeer(folderFor: 4, listing: ("sub", 0o040700))
        let removed = try await Self.removeTemporary(peer)
        #expect(removed.contains("remove \(Self.sub)/a.txt"))
        #expect(!removed.contains("rmdir \(Self.sub)"))
    }

    /// The temporary turned into a link while a folder inside it is being emptied: nothing in
    /// that folder goes, nor the folder.
    @Test func aFolderInsideATemporaryTurnedLinkIsKept() async throws {
        let peer = Self.swappingPeer(folderFor: 2, listing: ("sub", 0o040700))
        let removed = try await Self.removeTemporary(peer)
        #expect(!removed.contains { $0.contains(Self.sub) })
        #expect(!peer.requests.contains { $0.type == .opendir && UploadPeer.path($0) == Self.sub })
    }
}
