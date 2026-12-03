import SwiftUI

/// The Input menu, for the key window's session (`InputMenuContent`). A menu of its own, so the
/// View menu (and the Enter Full Screen item macOS adds to it) is left alone.
struct InputCommands: Commands {
    @FocusedValue(\.session) private var model

    var body: some Commands {
        CommandMenu("Input") { InputMenuContent(model: model) }
    }
}
