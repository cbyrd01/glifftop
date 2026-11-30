import Foundation
import GliffMachines
import GliffMacros
import GliffTransport
import SwiftUI

/// The macro editor, its own sheet over the machine sheet: the name, when and how often it
/// runs, its limit, "Stop the session", and the script. Done gives the macro back, and waits
/// while the script has a refused character or is too long; Cancel drops the edit.
struct MacroEditorView: View {
    @State var macro: Macro
    /// The host as typed in the machine sheet.
    let host: String
    /// The machine's screen, for the variables' sample values.
    let screen: ScreenChoice
    let done: (Macro) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let notes = self.notes
        VStack(alignment: .leading, spacing: 10) {
            Form {
                TextField("Name", text: $macro.name)
                LabeledContent("Runs") {
                    HStack {
                        Picker("When", selection: $macro.moment) {
                            ForEach(MacroMoment.allCases, id: \.self) { Text($0.label).tag($0) }
                        }
                        .labelsHidden()
                        if macro.moment.readsRuns {
                            Picker("How often", selection: $macro.runs) {
                                ForEach(MacroRuns.allCases, id: \.self) { Text($0.label).tag($0) }
                            }
                            .labelsHidden()
                        }
                    }
                }
                if macro.moment.limitRange.count > 1 {
                    LabeledContent("Time limit") {
                        HStack {
                            TextField("Seconds", value: $macro.timeLimit, format: .number)
                                .labelsHidden()
                                .frame(width: 56)
                            Stepper("Seconds", value: $macro.timeLimit, in: macro.moment.limitRange)
                                .labelsHidden()
                            Text("seconds")
                        }
                    }
                }
                if macro.moment == .before {
                    Toggle("Stop the session if this fails", isOn: $macro.stopsSessionOnFailure)
                }
            }
            ScriptTextView(text: $macro.script)
                .frame(minHeight: 180)
            if !notes.isEmpty {
                Text(notes.joined(separator: "\n"))
                    .font(.callout)
                    .foregroundStyle(.red)
            }
            if MacroText.namesAnotherShell(macro.script) {
                Text("Glifftop runs macros with sh; this line is ignored.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Text(
                "Runs with sh on \(host), as you, in your home folder. Start programs that should stay open detached; anything else still running when it ends is stopped. Its output goes to this Mac's macro log."
            )
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            RowDisclosureGroup("Variables and what Glifftop adds") {
                MacroVariablesView(macro: macro, screen: screen)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Done") {
                    done(macro)
                    dismiss()
                }
                .disabled(!macro.canRun || macro.name.allSatisfy(\.isWhitespace))
            }
        }
        .padding(20)
        .frame(minWidth: 560, idealWidth: 640, minHeight: 480, idealHeight: 560)
    }

    /// Why the script can't run (`Macro.canRun`), so Done waits: each refused character by
    /// line, at most five, and a script too long.
    private var notes: [String] {
        let problems = MacroText.refused(in: macro.script)
        var notes = problems.prefix(5).map(\.sentence)
        if problems.count > 5 { notes.append("And \(problems.count - 5) more.") }
        if macro.script.utf8.count > MacroLimits.scriptBytes {
            notes.append(MacroListProblem.scriptTooLarge(macro.id).message)
        }
        return notes
    }
}

extension MacroText.Problem {
    /// "Line 3 has a hidden formatting character (U+202E)."
    fileprivate var sentence: String {
        let what =
            switch kind {
            case .control: "a control character"
            case .format: "a hidden formatting character"
            case .separator: "a line or paragraph separator"
            }
        return "Line \(line) has \(what) (U+\(String(format: "%04X", codePoint)))."
    }
}
