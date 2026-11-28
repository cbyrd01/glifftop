import SwiftUI

/// A host's Files window, "Files on omarchy": its transfers.
struct FilesWindow: View {
    let request: FilesWindowRequest

    var body: some View {
        TransfersList(host: request.host)
            .frame(minWidth: 480, minHeight: 240)
            .navigationTitle("Files on \(request.host)")
    }
}
