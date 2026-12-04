import GliffClipboard
import GliffSession
import GliffTransport
import SwiftUI

/// Settings ▸ General: the screen options a new host or machine starts from, the clipboard
/// (asking first for a step up), and where Show as Windows puts its windows.
struct GeneralSettingsPane: View {
    @AppStorage(AppSettings.connectScreenKey) private var connectScreen = "focused"
    @AppStorage(AppSettings.virtualTextSizeKey) private var virtualTextSize = TextSize.mac.factor
    @AppStorage(AppSettings.scaleToFitKey) private var scaleToFit = false
    @AppStorage(AppSettings.resolutionKey) private var resolution = VirtualResolution.automatic
    @AppStorage(AppSettings.placeMonitorWindowsKey) private var placeMonitorWindows = false
    @StoredClipboardSharing private var clipboardSharing
    @State private var askingClipboard: ClipboardQuestion?

    var body: some View {
        Form {
            Section {
                Picker("Screen", selection: $connectScreen) {
                    Text(ScreenChoice.focused.label).tag("focused")
                    Text(ScreenChoice.virtual.label).tag("virtual")
                }
                // Through TextSize: a stored factor that's no step shows as the one connections use.
                Picker("Virtual screen text size", selection: textSize) {
                    ForEach(TextSize.allCases) { Text($0.label()).tag($0) }
                }
                Picker("Virtual screen resolution", selection: $resolution) {
                    ForEach(VirtualResolution.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                Toggle("Scale smaller screens to fit", isOn: $scaleToFit)
            }
            Section {
                Picker("Clipboard", selection: .askingFirst($clipboardSharing, asking: $askingClipboard)) {
                    ForEach(ClipboardSharing.allCases, id: \.self) { Text($0.label).tag($0) }
                }
            } footer: {
                SettingsNote("A machine with its own Clipboard setting keeps it.")
            }
            Section {
                Toggle("Place monitor windows in the host's order", isOn: $placeMonitorWindows)
            } footer: {
                SettingsNote(
                    "Show All Monitors ▸ Show as Windows puts the host's leftmost monitor on the Mac's leftmost display, and so on. Extra windows go on the last display."
                )
            }
        }
        .settingsPaneStyle()
        .clipboardSharingConfirmation($askingClipboard) {
            clipboardSharing = $0
        }
    }

    private var textSize: Binding<TextSize> {
        Binding(
            get: { TextSize(rawValue: virtualTextSize) ?? .mac },
            set: { virtualTextSize = $0.factor })
    }
}
