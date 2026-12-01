import GliffInput
import SwiftUI

/// Settings' "Send ⌘Tab and ⌘Space to the host" (`SystemShortcuts.enabled`), and with it on, the
/// tap's status: needing Accessibility (with "Allow…", explained before macOS asks), active, or
/// paused by another app's secure input.
struct SystemShortcutsSection: View {
    @Bindable private var shortcuts = SystemShortcuts.shared
    @State private var explaining = false

    var body: some View {
        Toggle("Send ⌘Tab and ⌘Space to the host", isOn: $shortcuts.enabled)
            // Secure input and the permission change without telling the app.
            .onAppear { shortcuts.recheck() }
            .alert("Allow Accessibility for Glifftop?", isPresented: $explaining) {
                Button("Continue") { shortcuts.requestAccess() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(
                    "Glifftop uses it only to take ⌘Tab and ⌘Space, with ⇧, ⌃ or ⌥, while a window has input captured, and send them to the host. macOS asks next, then opens Privacy & Security ▸ Accessibility, where you turn on Glifftop."
                )
            }
        Text(
            "While input is captured. Glifftop needs the Accessibility permission to take them from the Mac."
        )
        .font(.callout)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        status
            .font(.callout)
            .foregroundStyle(.secondary)
    }

    /// Off (the setting off) shows nothing.
    @ViewBuilder private var status: some View {
        switch shortcuts.status {
        case .off: EmptyView()
        case .needsAccessibility:
            HStack {
                Text("Needs Accessibility")
                Spacer()
                Button("Allow…") { explaining = true }
            }
        case .active: Text("Active")
        case .pausedSecureInput: Text("Paused: another app has secure input on")
        }
    }
}
