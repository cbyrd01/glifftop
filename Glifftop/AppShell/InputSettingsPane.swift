import GliffInput
import SwiftUI

/// Settings ▸ Input: the input mode each new window starts in, the Mac pointer where the
/// picture draws the host's, and sending ⌘Tab and ⌘Space to the host (`SystemShortcutsSection`).
struct InputSettingsPane: View {
    @AppStorage(AppSettings.inputModeKey) private var inputMode = CaptureMode.integrated.stored
    @AppStorage(AppSettings.showMacPointerKey) private var showMacPointer = false

    var body: some View {
        Form {
            Section {
                // Through `CaptureMode(stored:)`: a stored value that's neither shows as Integrated.
                Picker("Input", selection: mode) {
                    ForEach(CaptureMode.allCases, id: \.self) { Text($0.label).tag($0) }
                }
            } footer: {
                SettingsNote(
                    "Integrated: the pointer moves freely; over the toolbar ⌘ shortcuts are the Mac's. Capture: the pointer stays in the picture until Shift+Esc."
                )
            }
            Section {
                Toggle("Show the Mac pointer over the host's", isOn: $showMacPointer)
            } footer: {
                SettingsNote(
                    "A virtual screen, or a headless monitor, draws the host's pointer into the picture, a moment behind, so the Mac's is hidden over it while input is captured. This shows the Mac's too (under Capture, Glifftop's own arrow)."
                )
            }
            SystemShortcutsSection()
        }
        .settingsPaneStyle()
    }

    private var mode: Binding<CaptureMode> {
        Binding(get: { CaptureMode(stored: inputMode) }, set: { inputMode = $0.stored })
    }
}
