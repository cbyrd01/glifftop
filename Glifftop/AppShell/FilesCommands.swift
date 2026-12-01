import SwiftUI

/// Connection ▸ Show Files (⌥⌘F): the key window's host's Files window. Disabled without a
/// session.
struct FilesCommands: View {
    let model: SessionModel?

    var body: some View {
        Button("Show Files") { model?.showFiles() }
            .keyboardShortcut("f", modifiers: [.command, .option])
            .disabled(model?.isActive != true || model?.destination == nil)
    }
}
