import GliffMacros
import GliffTransport
import SwiftUI

/// The editor's "Variables and what Glifftop adds": what a script can read, with sample values,
/// the risk of two Hyprland sessions, and the text a run sends, built by the same code
/// (`MacroScript.preview`).
struct MacroVariablesView: View {
    let macro: Macro
    let screen: ScreenChoice

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                ForEach(Self.variables, id: \.name) { variable in
                    GridRow {
                        Text(variable.name)
                            .monospaced()
                            .textSelection(.enabled)
                        Text(variable.meaning)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .font(.callout)
            Text(
                "With two Hyprland sessions on the host, the one found can differ from the one Glifftop shows."
            )
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            Text("What a run sends, with sample values:")
                .font(.callout)
            ScrollView {
                Text(preview)
                    .monospaced()
                    .font(.caption)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 140)
        }
        .padding(.top, 4)
    }

    private var preview: String {
        Self.sent(macro.script, moment: macro.moment, screen: screen) ?? "Shown once the script can run."
    }

    /// The text a run of `script` at `moment` sends, with sample values; nil when it can't run.
    static func sent(_ script: String, moment: MacroMoment, screen: ScreenChoice) -> String? {
        try? MacroScript.preview(for: script, context: MacroContext.preview(for: moment, screen: screen))
    }

    private static let variables: [(name: String, meaning: String)] = [
        ("GLIFF_MOMENT", "When it runs: before, ready, manual or disconnect."),
        ("GLIFF_RECONNECT", "1 on a reconnect's try, else 0."),
        ("GLIFF_SCREEN", "The screen chosen: focused, virtual or monitor."),
        ("GLIFF_MONITOR", "The chosen monitor's name, for monitor only."),
        ("GLIFF_OUTPUT", "The screen's name on the host, once it exists."),
        ("GLIFF_HEADLESS", "1 for a virtual screen, else 0, once it exists."),
        ("HYPRLAND_INSTANCE_SIGNATURE", "The Hyprland session found on the host, when one answers."),
    ]
}
