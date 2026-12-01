import GliffFiles
import GliffTransport

/// The window's view of its drops, derived from `AppFiles`: the session keeps no state of its
/// own for them.
extension SessionModel {
    /// Whether a drop onto the picture is taken now: while the session streams.
    var takesDrops: Bool { hasPicture && !isReconnecting && destination != nil }

    /// The newest drop from this window it still shows.
    var shownTransfer: TransferBatch? { AppFiles.shared.shownBatch(for: self) }

    /// The picture's drop: taken while the session streams, copied to the host's Downloads.
    func fileDrop(hovering: @escaping (Bool) -> Void) -> FileDrop {
        let files = AppFiles.shared
        return FileDrop(
            takes: takesDrops, hovering: hovering,
            dropped: { [weak self] urls, promises in
                if let self {
                    files.drop(urls, promises: promises, from: self)
                } else if let promises {
                    // The window went while its promised files arrived.
                    files.discardPromiseFolder(promises)
                }
            },
            preparePromiseFolder: files.preparePromiseFolder, takePromiseFolder: files.takePromiseFolder,
            makePromiseFolder: files.makePromiseFolder)
    }

    /// Opens this host's Files window.
    func showFiles() {
        guard let host = destination?.value else { return }
        AppFiles.shared.showFiles(host: host)
    }
}
