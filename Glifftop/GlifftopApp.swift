import SwiftUI

@main
struct GlifftopApp: App {
    @NSApplicationDelegateAdaptor private var appDelegate: AppDelegate

    var body: some Scene {
        // Each window or tab its own session (`SessionWindow`); none comes back at launch.
        WindowGroup(for: TabRequest.self) { $request in
            SessionWindow(request: request)
                .filesWindowOpener()
                .onAppear {
                    AppPorts.shared.start()
                    MacroEnvironment.prepare()
                    AppFiles.shared.start()
                    appDelegate.beforeQuit = {
                        // Before the connections close: a cancelled transfer cleans up on its host,
                        // and a session runs its disconnect macros, side by side, so neither's
                        // time limit waits on the other's.
                        async let files: Void = AppFiles.shared.quit()
                        async let sessions: Void = OpenSessions.shared.shutdownAll()
                        _ = await (files, sessions)
                        await AppConnections.closeAll()
                        await MacroEnvironment.flush()
                    }
                    appDelegate.guardsQuit = { OpenSessions.shared.models.contains { $0.canDisconnect } }
                    appDelegate.transfersRunning = { AppFiles.shared.hostsWithWork }
                }
        } defaultValue: {
            TabRequest()
        }
        .restorationBehavior(.disabled)
        .windowResizability(.contentSize)
        // A remote desktop's height is the picture's: the toolbar takes as little as it can.
        .windowToolbarStyle(.unifiedCompact)
        .commands {
            ConnectionCommands()
            ViewCommands()
            InputCommands()
            HelpCommands()
            #if DEBUG
                DebugCommands()
            #endif
        }
        // One per host, the home of its transfers; none comes back at launch.
        WindowGroup(id: "files", for: FilesWindowRequest.self) { $request in
            if let request {
                FilesWindow(request: request)
                    .filesWindowOpener()
            }
        }
        .restorationBehavior(.disabled)
        Settings {
            SettingsView()
        }
        #if DEBUG
            // Opened from Debug ▸ Protocol Inspector only, not listed in the Window menu too.
            Window("Protocol Inspector", id: "inspector") {
                InspectorView()
            }
            .commandsRemoved()
            .restorationBehavior(.disabled)
        #endif
    }
}
