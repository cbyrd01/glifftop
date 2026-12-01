import SwiftUI

/// The toolbar's Files item: the `folder` symbol, which opens the host's Files window, and
/// beside it the window's newest drop with its button.
struct FilesToolbarItem: View {
    let model: SessionModel

    var body: some View {
        // No spacing of its own: with no drop shown, the item's glass is the button's alone.
        HStack(spacing: 0) {
            Button("Files", systemImage: "folder") { model.showFiles() }
                .help("Files on \(model.host)")
            WindowTransferStatus(model: model, leading: 8)
        }
    }
}
