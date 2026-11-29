import Foundation
import GliffFiles
import GliffSFTP
import UniformTypeIdentifiers

/// One item of the folder a Files window shows, as its table draws and sorts it. The name and
/// kind are worked out once, as the row is made, since sorting reads them over and over.
nonisolated struct FilesRow: Identifiable, Hashable, Sendable {
    let entry: RemoteEntry
    let path: RemotePath
    let name: String
    /// The content type a drag out promises.
    let contentType: UTType
    /// The Kind column: Finder's word for a file's type, else the special kind's.
    let kindText: String

    init(entry: RemoteEntry, path: RemotePath) {
        self.entry = entry
        self.path = path
        name = entry.name.shown
        let kind = entry.shownKind
        contentType =
            kind == .directory
            ? .folder : UTType(filenameExtension: (name as NSString).pathExtension) ?? .data
        kindText =
            switch kind {
            case .directory: "Folder"
            case .regular: contentType == .data ? "Document" : contentType.localizedDescription ?? "Document"
            case .link: "Link"
            case .fifo: "FIFO"
            case .socket: "Socket"
            case .device: "Device"
            case .unknown: "Unknown"
            }
    }

    var id: RemoteName { entry.name }
    var isFolder: Bool { entry.shownKind == .directory }

    var symbol: String {
        let isLink = entry.kind == .link
        return switch entry.shownKind {
        case .directory: isLink ? "folder.badge.questionmark" : "folder"
        case .regular: isLink ? "doc.badge.arrow.up" : "doc"
        case .link: "arrow.up.right.square"
        case .fifo, .socket, .device, .unknown: "questionmark.square.dashed"
        }
    }

    /// A file's size; a link's own size isn't its target's, so a link has none.
    var sizeText: String {
        guard entry.kind == .regular, let size = entry.size else { return "--" }
        return Int64(clamping: size).formatted(.byteCount(style: .file))
    }

    var modified: Date? { entry.modified.map { Date(timeIntervalSince1970: TimeInterval($0)) } }

    // Sort keys, never optional.
    var sortSize: UInt64 { entry.kind == .regular ? entry.size ?? 0 : 0 }
    var sortModified: Date { modified ?? .distantPast }

    /// By path: equal rows have the same one (`RemoteEntry` isn't `Hashable`).
    func hash(into hasher: inout Hasher) { hasher.combine(path) }
}
