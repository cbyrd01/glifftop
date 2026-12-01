import Foundation
import GliffMacros
import GliffSession
import GliffTransport

/// The app's connections to hosts: one signed-in ssh per destination, shared by its sessions
/// and Get Screens, so a host asks for one approval, not one per window or listing; and a
/// separate one for port forwards and files, which shows no question.
enum AppConnections {
    static let shared = HostConnections(open: SystemSSH.opener(helper: helper))
    /// Port forwards' and files' own connection to each host: batch mode, with no helper, so it
    /// signs in with a key or agent or not at all; its packets are marked as bulk traffic.
    static let separate = HostConnections(open: SystemSSH.opener(marking: .bulk))
    /// Where port forwards and files go: the separate connection while Settings' setting is on
    /// and it opens, else the shared one.
    static let route = BulkRoute(
        shared: shared, separate: separate, usesSeparate: AppSettings.usesSeparateConnection)

    /// The askpass helper in the app's bundle; without it ssh asks nothing, and a sign-in that
    /// needs an answer fails.
    private static var helper: URL? {
        let url = Bundle.main.bundleURL.appending(path: "Contents/Helpers/glifftop-askpass")
        return FileManager.default.isExecutableFile(atPath: url.path(percentEncoded: false)) ? url : nil
    }

    /// A session's way to the host: gliff-server as a channel on its shared connection.
    /// `fresh`: the person's own attempt, which asks for a sign-in again. `asker`: the window
    /// that answers the sign-in's questions. `before`: the connect's `before` macros, which the
    /// channel waits for (`BeforeSessionTransport`).
    static func session(
        on target: SSHTarget, serverArguments: [String], fresh: Bool, asker: any SignInAsker,
        before: BeforeGate? = nil
    ) -> any Transport {
        let command = SSHCommand(target: target, serverArguments: serverArguments).remoteCommand
        // A session start may try the separate connection again; Get Screens and a manual
        // macro don't, as they open no forwards or files.
        route.connected(target, fresh: fresh)
        let channel = ChannelTransport(
            connections: shared, target: target, command: command, fresh: fresh, asker: asker)
        guard let before else { return channel }
        return BeforeSessionTransport(inner: channel, prepare: before.wait)
    }

    /// Runs macros on `target`'s shared connection, as one-shot channels.
    static func macroRunner(on target: SSHTarget) -> MacroRunner {
        MacroRunner(connections: shared, target: target)
    }

    /// Ends every connection: at quit, once the sessions have said Bye.
    static func closeAll() async {
        async let first: Void = shared.closeAll()
        await separate.closeAll()
        await first
    }

    /// Every session's input waits after another session's modifier release.
    static let inputBarrier = InputBarrier()
}
