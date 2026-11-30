import CoreTransferable
import GliffFiles
import GliffTransport
import Synchronization
import UniformTypeIdentifiers

/// A Files row dragged out: a file promise that the receiver (Finder) resolves when the drag
/// drops, downloading the item through `AppFiles.dragOut` while the Transfers list shows it.
/// A folder goes as a folder, and a file as its own kind (an image, a movie, a PDF…, for a
/// receiver that takes only those) and as data, whatever its name says (a plain file named as
/// a package, `.pages` or `.app`, too); a special file carries nothing.
/// Off the main actor: as the app quits, the system asks for the file with the main thread
/// waiting, so a drag never asked for before then refuses at once.
nonisolated struct RemoteItemDrag: Transferable {
    /// This drag, for its one download however often the system asks.
    let id = UUID()
    let path: RemotePath
    let name: String
    let isFolder: Bool
    let canDownload: Bool
    let host: String
    let asker: SignInQueue

    static var transferRepresentation: some TransferRepresentation {
        item(.folder) { $0.isFolder }
        file(.image)
        file(.movie)
        file(.audio)
        file(.pdf)
        file(.text)
        item(.data) { !$0.isFolder }
    }

    /// A file of `type`'s kind, by its name's extension.
    private static func file(_ type: UTType) -> some TransferRepresentation<Self> {
        item(type) { !$0.isFolder && $0.type.conforms(to: type) }
    }

    /// The item as `type`, downloaded when the drop asks, for a drag `when` holds.
    private static func item(_ type: UTType, when: @escaping @Sendable (Self) -> Bool)
        -> some TransferRepresentation<Self>
    {
        FileRepresentation(exportedContentType: type) { try await $0.download() }
            .exportingCondition { $0.canDownload && when($0) }
            .suggestedFileName(\.name)
    }

    private var type: UTType { UTType(filenameExtension: (name as NSString).pathExtension) ?? .data }

    private func download() async throws -> SentTransferredFile {
        guard !AppFiles.quitting.load(ordering: .relaxed) else { throw CocoaError(.userCancelled) }
        return SentTransferredFile(try await AppFiles.shared.dragOut(id, path, host: host, asker: asker))
    }
}
