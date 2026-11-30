import SwiftUI

/// A host's batches, newest first, each its line with its button; a finished one stays until
/// dismissed. The home of every batch to the host; Try Again asks about taken names in
/// `files`'s window.
struct TransfersList: View {
    let host: String
    let files: FilesModel

    var body: some View {
        let batches = AppFiles.shared.batches[host] ?? []
        if batches.isEmpty {
            ContentUnavailableView("No Transfers", systemImage: "arrow.up.arrow.down")
        } else {
            List(batches.reversed()) { batch in
                TransferStatusView(batch: batch, host: host, model: nil, files: files, keepsFinished: true)
            }
        }
    }
}
