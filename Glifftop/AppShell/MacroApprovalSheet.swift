import GliffMacros
import GliffTransport
import SwiftUI

/// The question before a macro runs that isn't approved (spec 7.3): its whole script, numbered
/// and escaped as `sh` reads it, and Don't Run, Run or Always Run. No default button: Return
/// does nothing; Escape is Don't Run.
struct MacroApprovalSheet: View {
    let macro: Macro
    /// The host as typed.
    let host: String
    /// The window's screen, for the sample values in "What Glifftop adds".
    let screen: ScreenChoice
    /// Asked at Connection ▸ Run Macro: it runs now, as `manual`.
    let atRunMacro: Bool
    /// With no key, Always Run can't be kept and says so.
    let canRemember: Bool
    let answer: (MacroAnswer, _ always: Bool) -> Void

    var body: some View {
        let shown = MacroText.escapedForApproval(macro.script)
        let lines = Self.lines(of: shown.text)
        VStack(alignment: .leading, spacing: 12) {
            Text("Run “\(macro.name)” on \(host)?")
                .font(.title3)
            Text(when)
            if shown.escapedCount > 0 {
                Text(escapedNotice(shown.escapedCount))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            ScrollView([.vertical, .horizontal]) {
                Text(numbered(lines))
                    .font(.body.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
            }
            .frame(minHeight: 120, maxHeight: 320)
            .background(.background.secondary, in: .rect(cornerRadius: 6))
            Text(lines.count == 1 ? "1 line" : "\(lines.count) lines")
                .font(.caption)
                .foregroundStyle(.secondary)
            RowDisclosureGroup("What Glifftop adds") {
                ScrollView {
                    Text(added)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 140)
            }
            Text(
                "It runs as you on \(host) over your ssh connection. Glifftop asks again if the script changes."
            )
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Don’t Run", role: .cancel) { answer(.dontRun, false) }
                    .keyboardShortcut(.cancelAction)
                Button("Run") { answer(.run, false) }
                Button(canRemember ? "Always Run" : "Run (can’t remember)") { answer(.run, canRemember) }
            }
        }
        .padding(20)
        .frame(width: 560, alignment: .leading)
        .interactiveDismissDisabled()
        .cancelsOnExit { answer(.dontRun, false) }
    }

    /// When it runs, in words: "It runs once the screen exists, each time you connect."
    private var when: String {
        atRunMacro ? "It runs now, from Run Macro." : "It runs \(macro.sentence)."
    }

    private func escapedNotice(_ count: Int) -> String {
        count == 1 ? "1 character is shown as \\u{…}." : "\(count) characters are shown as \\u{…}."
    }

    /// Each line with its number, right-aligned.
    /// The script's lines: its last newline ends its last line and starts no new one.
    private static func lines(of text: String) -> [Substring] {
        var lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        if lines.count > 1, lines.last == "" { lines.removeLast() }
        return lines
    }

    private func numbered(_ lines: [Substring]) -> String {
        let width = String(lines.count).count
        return lines.enumerated().map { index, line in
            let number = String(index + 1)
            return String(repeating: " ", count: width - number.count) + number + "  " + line
        }
        .joined(separator: "\n")
    }

    /// The text a run sends, with sample values, the screen's name not known yet as a
    /// placeholder.
    private var added: String {
        let sent = MacroVariablesView.sent(
            macro.script, moment: atRunMacro ? .manual : macro.moment, screen: screen)
        return sent.map { MacroText.escapedForApproval($0).text } ?? "The script can’t run."
    }
}

extension View {
    /// The window's macro questions, one sheet at a time.
    func macroApprovalSheet(_ model: SessionModel) -> some View {
        modifier(MacroApprovalPresenter(model: model))
    }
}

/// Presents the window's first macro question as the sign-in sheet is presented: once no other
/// sheet or alert of the model's shows, and a new one only while the window is ready
/// (`SignInPrompter.windowReady`, from `AttentionTracker`, which the question also draws the
/// person to). A sheet shown stays shown after that.
private struct MacroApprovalPresenter: ViewModifier {
    let model: SessionModel
    /// The question shown while the window was ready, kept shown after it isn't.
    @State private var released: UUID?

    private var ready: Bool { model.signIn.windowReady }

    private var presented: Macro? {
        guard model.machineEdit == nil, model.signIn.current == nil, model.askingClipboard == nil,
            let macro = model.macros.pendingApprovals.first, ready || macro.id == released
        else { return nil }
        return macro
    }

    func body(content: Content) -> some View {
        let macros = model.macros
        content
            .sheet(item: Binding(get: { presented }, set: { _ in })) { macro in
                MacroApprovalSheet(
                    macro: macro, host: model.host, screen: model.screenChoice,
                    atRunMacro: macros.asksAtRunMacro, canRemember: MacroEnvironment.sealer.canRemember
                ) { answer, always in
                    macros.answer(macro, answer, always: always)
                }
            }
            .onChange(of: ready, initial: true) { release() }
            .onChange(of: macros.pendingApprovals.first?.id) { release() }
    }

    private func release() {
        if ready { released = model.macros.pendingApprovals.first?.id }
    }
}
