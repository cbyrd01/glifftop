import GliffFiles
import SwiftUI

/// An upload's name clash in the Files window, as Finder asks it: "An item named "report.pdf"
/// already exists in "Downloads"." with Replace (not for a folder), Keep Both and Stop, and
/// "Apply to all" for the rest of the batch.
struct NameClashSheet: View {
    let question: ClashQuestion
    @State private var applyToAll = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(
                "An item named \u{201C}\(question.name)\u{201D} already exists in \u{201C}\(question.folder)\u{201D}."
            )
            .font(.headline)
            .fixedSize(horizontal: false, vertical: true)
            Toggle("Apply to all", isOn: $applyToAll)
            HStack {
                Button("Stop", role: .cancel) { answer(.stop) }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                if question.canReplace {
                    Button("Replace") { answer(.replace) }
                }
                Button("Keep Both") { answer(.keepBoth) }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 420)
        .interactiveDismissDisabled()
    }

    private func answer(_ choice: ClashChoice) {
        question.answer(ClashAnswer(choice, applyToAll: applyToAll))
    }
}
