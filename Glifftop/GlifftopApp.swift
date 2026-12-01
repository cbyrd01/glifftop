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
                    AppFiles.shared.start()
                    appDelegate.beforeQuit = {
                        // First: a cancelled transfer cleans up on its host over the connection.
                        await AppFiles.shared.quit()
                        await OpenSessions.shared.shutdownAll()
                        await AppConnections.closeAll()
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
            Window("Protocol Inspector", id: "inspector") {
                InspectorView()
            }
            .restorationBehavior(.disabled)
        #endif
    }
}
