import SwiftUI

/// The session's controls in the window's toolbar, in three groups: the screen (and a virtual
/// screen's text size); the Input menu, the shared clipboard, the ports and the files; and
/// Connection Info and Disconnect. Hidden while no session is shown; each is in the menu bar
/// too.
struct SessionToolbar: ToolbarContent {
    @Bindable var model: SessionModel

    var body: some ToolbarContent {
        // The text menus get room either side, as the round buttons have.
        ToolbarItem { ScreenMenu(model: model, labelPadding: 6) }
            .hidden(!model.isActive)
        ToolbarItem { TextSizeMenu(model: model, labelPadding: 6) }
            .hidden(!model.isActive || !model.isVirtual)
        ToolbarSpacer(.fixed)
            .hidden(!model.isActive)
        ToolbarItem {
            Menu {
                InputMenuContent(model: model, bindsShortcut: false)
            } label: {
                Label("Input", systemImage: "keyboard")
            }
            .help("Input")
        }
        .hidden(!model.isActive)
        ToolbarItem { ClipboardToolbarItem(model: model) }
            .hidden(!model.isActive)
        ToolbarItem { PortsToolbarItem(model: model) }
            .hidden(!model.isActive)
        ToolbarItem { FilesToolbarItem(model: model) }
            .hidden(!model.isActive)
        ToolbarSpacer(.fixed)
            .hidden(!model.isActive)
        ToolbarItemGroup {
            Button {
                model.showsConnectionInfo.toggle()
            } label: {
                Label {
                    Text("Connection Info")
                } icon: {
                    // A `ready` or `manual` macro failed since Connection Info last showed.
                    Image(systemName: "info.circle")
                        .overlay(alignment: .topTrailing) {
                            if model.macros.hasUnseenFailure { UnseenDot(color: .red) }
                        }
                }
            }
            .accessibilityValue(model.macros.hasUnseenFailure ? "A macro failed" : "")
            .disabled(!model.hasPicture)
            Button("Disconnect", systemImage: "power", action: model.backToMachines)
                .disabled(!model.canDisconnect)
        }
        .hidden(!model.isActive)
    }
}
