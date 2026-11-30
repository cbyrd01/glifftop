import AppKit
import GliffMacros
import SwiftUI

/// The macro editor's script field: monospaced plain text with every substitution and check
/// that would change what `sh` reads turned off (smart quotes and dashes, text replacement and
/// completion, autocorrection, spelling and grammar, data detection, inline predictions,
/// Writing Tools), which `TextEditor` can't all do on macOS. Pasted `\r\n` and `\r` become
/// `\n`, and the characters `MacroText.isMarked` names are marked.
struct ScriptTextView: NSViewRepresentable {
    @Binding var text: String

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.borderType = .bezelBorder
        guard let view = scroll.documentView as? NSTextView else { return scroll }
        view.isRichText = false
        view.importsGraphics = false
        view.allowsUndo = true
        view.usesFindBar = true
        view.font = .monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticTextCompletionEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.isContinuousSpellCheckingEnabled = false
        view.isGrammarCheckingEnabled = false
        view.isAutomaticDataDetectionEnabled = false
        view.isAutomaticLinkDetectionEnabled = false
        view.smartInsertDeleteEnabled = false
        view.inlinePredictionType = .no
        view.writingToolsBehavior = .none
        view.string = text
        view.delegate = context.coordinator
        Coordinator.mark(view)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.text = $text
        guard let view = scroll.documentView as? NSTextView, !view.string.utf8.elementsEqual(text.utf8)
        else { return }
        view.string = text
        Coordinator.mark(view)
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>

        init(text: Binding<String>) { self.text = text }

        /// Text with `\r` in it goes in with `\n` instead, as one undoable change.
        func textView(
            _ view: NSTextView, shouldChangeTextIn range: NSRange, replacementString: String?
        ) -> Bool {
            guard let replacementString else { return true }
            let normal = MacroText.normalisingLineEnds(replacementString)
            guard !normal.utf8.elementsEqual(replacementString.utf8) else { return true }
            view.insertText(normal, replacementRange: range)
            return false
        }

        /// No word completion (Option-Escape): it would type words `sh` never asked for.
        func textView(
            _ view: NSTextView, completions words: [String], forPartialWordRange range: NSRange,
            indexOfSelectedItem index: UnsafeMutablePointer<Int>?
        ) -> [String] { [] }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            text.wrappedValue = view.string
            Self.mark(view)
        }

        private static let markColor = NSColor.systemOrange.withAlphaComponent(0.4)

        /// Marks each character `MacroText.isMarked` names with a background.
        static func mark(_ view: NSTextView) {
            guard let storage = view.textStorage else { return }
            storage.beginEditing()
            storage.removeAttribute(.backgroundColor, range: NSRange(location: 0, length: storage.length))
            var offset = 0
            for scalar in view.string.unicodeScalars {
                let length = scalar.utf16.count
                if MacroText.isMarked(scalar) {
                    storage.addAttribute(
                        .backgroundColor, value: markColor,
                        range: NSRange(location: offset, length: length))
                }
                offset += length
            }
            storage.endEditing()
        }
    }
}
