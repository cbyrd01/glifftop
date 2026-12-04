import GliffInput
import SwiftUI

/// Settings ▸ Input: the input mode each new window starts in, and sending ⌘Tab and ⌘Space to
/// the host (`SystemShortcutsSection`).
struct InputSettingsPane: View {
    @AppStorage(AppSettings.inputModeKey) private var inputMode = CaptureMode.integrated.stored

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
            SystemShortcutsSection()
        }
        .settingsPaneStyle()
    }

    private var mode: Binding<CaptureMode> {
        Binding(get: { CaptureMode(stored: inputMode) }, set: { inputMode = $0.stored })
    }
}
