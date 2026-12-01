import Testing

@testable import GliffMacros
@testable import GliffTransport

/// What the editor says about a script: a `#!` line naming another shell, the characters it
/// marks, and the text a run sends, with sample values.
@Suite struct MacroEditorTextTests {
    static let shOrNone = [
        "#!/bin/sh\necho", "#! /bin/sh -e", "#!/usr/bin/env sh", "echo hi", "", "# #!/bin/bash",
        "#!/usr/bin/env -S sh -e", "#!/usr/bin/env -i sh", "#!/usr/bin/env LANG=C sh",
    ]

    @Test(arguments: shOrNone)
    func shOrNoLineIsntNoted(_ script: String) {
        #expect(!MacroText.namesAnotherShell(script))
    }

    @Test(arguments: [
        "#!/bin/bash\necho", "#!/usr/bin/env bash", "#!", "#!/usr/bin/env", "#!/bin/zsh -f",
        "#!/usr/bin/env -S bash",
    ])
    func anotherShellIsNoted(_ script: String) {
        #expect(MacroText.namesAnotherShell(script))
    }

    @Test func nonASCIIWhitespaceAndRefusedCharactersAreMarked() {
        #expect(MacroText.isMarked("\u{A0}"))
        #expect(MacroText.isMarked("\u{3000}"))
        #expect(MacroText.isMarked("\u{202E}"))
        #expect(MacroText.isMarked("\u{0}"))
    }

    @Test func asciiTextAndLettersArent() {
        for scalar: Unicode.Scalar in [" ", "\t", "\n", "a", "\"", "-", "é", "日"] {
            #expect(!MacroText.isMarked(scalar))
        }
    }

    @Test func thePreviewIsTheRunsTextWithASampleToken() throws {
        let context = MacroContext.preview(for: .ready, screen: .virtual)
        let preview = try MacroScript.preview(for: "echo hi\n", context: context)
        let token = try #require(MacroToken(hex: String(repeating: "0", count: 32)))
        let text = try MacroScript.text(for: "echo hi\n", context: context, token: token)
        #expect(preview == String(decoding: text, as: UTF8.self))
    }

    /// The editor's second Runs picker: only `before` and `ready` macros read `runs`, and it
    /// offers every choice.
    @Test func onlyBeforeAndReadyReadRuns() {
        #expect(MacroMoment.allCases.filter(\.readsRuns) == [.before, .ready])
        #expect(MacroRuns.allCases == [.everyConnect, .firstConnect])
    }

    @Test func aScriptThatCantRunHasNoPreview() {
        let context = MacroContext.preview(for: .ready, screen: .virtual)
        #expect(throws: MacroTextError.cannotRun) {
            try MacroScript.preview(for: "echo \u{202E}\n", context: context)
        }
    }
}
