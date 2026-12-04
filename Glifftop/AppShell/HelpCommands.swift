import Foundation
import SwiftUI

/// The Help menu, in place of the system's item (which has no help book to show): the user's
/// guide, its known issues, a new bug or feature issue, and the repository, each opened on
/// GitHub in the default browser.
struct HelpCommands: Commands {
    @Environment(\.openURL) private var openURL

    var body: some Commands {
        CommandGroup(replacing: .help) {
            // No ⌘?: the Mac keeps it for the Help menu's search, which finds these items.
            Button("Glifftop Help") { open(.guide) }
            Button("Known Issues") { open(.knownIssues) }
            Divider()
            Button("Report a Bug…") { open(.reportBug) }
            Button("Request a Feature…") { open(.requestFeature) }
            Divider()
            Button("Glifftop on GitHub") { open(.repository) }
        }
    }

    private func open(_ link: HelpLink) {
        if let url = link.url { openURL(url) }
    }
}

/// Where the Help menu's items go, each a path in the repository on GitHub; the guide and the
/// known issues are read at `main`.
enum HelpLink: String {
    case repository = ""
    case guide = "/blob/main/docs/README.md"
    case knownIssues = "/blob/main/docs/known-issues.md"
    case reportBug = "/issues/new?template=bug.yml"
    case requestFeature = "/issues/new?template=feature.yml"

    var url: URL? { URL(string: "https://github.com/cbyrd01/glifftop" + rawValue) }
}
