import GliffMacros
import SwiftUI

/// Settings' Macros: "Run macros automatically" (`AppSettings.runsMacrosAutomatically`), and
/// Clear Macro Logs…, which asks first.
struct MacroSettingsSection: View {
    @AppStorage(AppSettings.runsMacrosAutomaticallyKey) private var automatic = true
    @State private var confirmingClear = false

    var body: some View {
        Toggle("Run macros automatically", isOn: $automatic)
        Text("Off: only Connection ▸ Run Macro runs them.")
            .font(.callout)
            .foregroundStyle(.secondary)
        Button("Clear Macro Logs…") { confirmingClear = true }
            .confirmationDialog("Clear every machine's macro log?", isPresented: $confirmingClear) {
                Button("Clear Macro Logs", role: .destructive) { MacroEnvironment.logs.clearAll() }
            } message: {
                Text("The record of each macro's runs and output on this Mac is deleted.")
            }
    }
}
