import GliffMachines
import GliffMacros
import SwiftUI

/// The ended screen when a `before` macro set to stop the session failed (spec 7.7): which one,
/// how it ended in fixed words, Show Log, and Back to Machines (the default and the cancel).
/// No Try Again: it would run the macro again.
struct MacroFailedView: View {
    let model: SessionModel

    var body: some View {
        let failed = model.macros.stoppingFailure
        VStack(spacing: 12) {
            Text(failed.map { "“\($0.name)” failed on \(model.host)" } ?? "A start macro failed.")
                .font(.headline)
            if let failed {
                Text(Self.reason(failed.result))
                    .foregroundStyle(.secondary)
            }
            HStack {
                if let id = model.machine?.id { MacroLogButton(machineID: id) }
                Button("Back to Machines", action: model.backToMachines)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .multilineTextAlignment(.center)
        .background {
            // Escape too: Back to Machines is the cancel as well as the default. A button with
            // the shortcut takes it wherever the focus is.
            Button("Back to Machines", action: model.backToMachines)
                .keyboardShortcut(.cancelAction)
                .opacity(0)
                .accessibilityHidden(true)
        }
    }

    /// "It exited with status 1 before the session started, …", in the result's fixed words.
    static func reason(_ result: MacroResult) -> String {
        let stops = "it is set to stop the session when it fails."
        if case .exited(let status) = result {
            return "It exited with status \(status) before the session started, and \(stops)"
        }
        return "\(result.words). It ran before the session, and \(stops)"
    }
}
