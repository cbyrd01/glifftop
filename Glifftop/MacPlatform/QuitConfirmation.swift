import AppKit

/// Quitting while a transfer is queued or running asks first: "A transfer to omarchy is still
/// running. Quit anyway?", with Quit and Cancel.
@MainActor enum QuitConfirmation {
    /// Whether the person chose Quit, for transfers to `hosts`.
    static func confirms(hosts: [String]) -> Bool {
        let alert = NSAlert()
        alert.messageText = message(hosts: hosts)
        alert.informativeText = "Quitting stops them."
        alert.addButton(withTitle: "Quit")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    static func message(hosts: [String]) -> String {
        if hosts.count == 1 { return "A transfer to \(hosts[0]) is still running. Quit anyway?" }
        return "Transfers to \(hosts.formatted(.list(type: .and))) are still running. Quit anyway?"
    }
}
