import GliffClipboard
import GliffInput
import GliffMachines
import GliffSession
import GliffTransport
import SwiftUI

/// The app's defaults (Settings), stored in `UserDefaults`: the options a new host or machine
/// starts from (`defaultOptions`), whether the clipboard is shared, passwords included or not,
/// and the input mode a new window starts in.
enum AppSettings {
    /// "focused" or "virtual".
    static let connectScreenKey = "connectScreen"
    /// A `TextSize` factor.
    static let virtualTextSizeKey = "virtualTextSize"
    static let scaleToFitKey = "scaleToFit"
    /// A `VirtualResolution` raw value.
    static let resolutionKey = "virtualResolution"
    /// "Reconnect automatically": on unless turned off.
    static let reconnectsKey = "reconnects"
    /// Whether the clipboard is shared (`ClipboardSharing`): off until turned on, which asks
    /// first.
    static let shareClipboardKey = "shareClipboard"
    /// Whether a password manager's copies are shared too (`ClipboardSharing.withPasswords`):
    /// off until turned on, which asks first; turning sharing off clears it.
    static let includePasswordsKey = "includePasswords"
    /// View ▸ Show Status Bar, app-wide; off by default.
    static let showsStatusBarKey = "showsStatusBar"
    /// View ▸ Show Hidden Files in every Files window; off by default.
    static let showsHiddenFilesKey = "showsHiddenFiles"
    /// The input mode a new window starts in (`CaptureMode.stored`); Integrated by default.
    static let inputModeKey = "inputMode"
    /// "Forward new ports automatically" (`AppPorts.automatic`), app-wide; off by default.
    static let forwardNewPortsKey = "forwardNewPortsAutomatically"
    /// Show All Monitors ▸ Show as Windows puts the windows on the Mac's displays in the host's
    /// order (`MonitorPlacement`); off by default. An app setting: it depends on this Mac's
    /// displays.
    static let placeMonitorWindowsKey = "placeMonitorWindows"
    /// Settings ▸ Input: the Mac pointer shown too where the video draws the host's
    /// (`StreamingView`); off by default.
    static let showMacPointerKey = "showMacPointer"
    /// Settings ▸ Macros: Run macros automatically, on unless turned off; off, only Connection ▸ Run
    /// Macro runs them.
    static let runsMacrosAutomaticallyKey = "macrosRunAutomatically"
    /// Settings ▸ Connection: port forwards and files on a separate connection to each host; on
    /// unless turned off.
    static let separateConnectionKey = "separateConnection"
    /// The Settings pane last shown (`SettingsPane`).
    static let settingsPaneKey = "settingsPane"

    /// Settings' input mode, which each new window starts in.
    static var inputMode: CaptureMode {
        CaptureMode(stored: UserDefaults.standard.string(forKey: inputModeKey))
    }

    /// The options a host not yet saved, or a new machine, starts from.
    static var defaultOptions: MachineOptions {
        let defaults = UserDefaults.standard
        return MachineOptions(
            screen: defaults.string(forKey: connectScreenKey) == "virtual" ? .virtual : .focused,
            textSize: TextSize(rawValue: defaults.double(forKey: virtualTextSizeKey)) ?? .mac,
            resolution: defaults.string(forKey: resolutionKey).flatMap(VirtualResolution.init) ?? .automatic,
            scaleToFit: defaults.bool(forKey: scaleToFitKey),
            reconnects: defaults.object(forKey: reconnectsKey) as? Bool ?? true)
    }
    static var placesMonitorWindows: Bool { UserDefaults.standard.bool(forKey: placeMonitorWindowsKey) }
    static var usesSeparateConnection: Bool {
        UserDefaults.standard.object(forKey: separateConnectionKey) as? Bool ?? true
    }
    static var runsMacrosAutomatically: Bool {
        UserDefaults.standard.object(forKey: runsMacrosAutomaticallyKey) as? Bool ?? true
    }
    /// Settings' Share the clipboard, which a machine with no setting of its own follows.
    static var clipboardSharing: ClipboardSharing {
        let defaults = UserDefaults.standard
        return ClipboardSharing(
            share: defaults.bool(forKey: shareClipboardKey),
            includePasswords: defaults.bool(forKey: includePasswordsKey))
    }
}

/// Settings, as the Mac's settings windows: a pane per `SettingsPane`, chosen in the toolbar,
/// reopened on the one last shown.
struct SettingsView: View {
    // A stored name that's no pane shows General.
    @AppStorage(AppSettings.settingsPaneKey) private var pane = SettingsPane.general

    var body: some View {
        TabView(selection: $pane) {
            Tab("General", systemImage: "gearshape", value: .general) { GeneralSettingsPane() }
            Tab("Input", systemImage: "keyboard", value: .input) { InputSettingsPane() }
            Tab("Connection", systemImage: "network", value: .connection) { ConnectionSettingsPane() }
            Tab("Macros", systemImage: "play.rectangle", value: .macros) { MacrosSettingsPane() }
        }
    }
}

/// Settings' panes, kept under `AppSettings.settingsPaneKey`.
enum SettingsPane: String {
    case general, input, connection, macros
}

extension View {
    /// A settings pane's form: grouped, as wide as every pane, as tall as its content.
    func settingsPaneStyle() -> some View {
        formStyle(.grouped)
            .frame(width: 420)
            .fixedSize()
    }
}

/// A setting's explanation, under its section.
struct SettingsNote: View {
    private let text: LocalizedStringKey

    init(_ text: LocalizedStringKey) { self.text = text }

    var body: some View {
        Text(text)
            .fixedSize(horizontal: false, vertical: true)
    }
}
