import GliffTransport
import SwiftUI

/// Settings ▸ Connection's separate connection: whether port forwards and files go on a separate
/// connection to each host (`AppSettings.usesSeparateConnection`); a change moves them
/// (`AppConnections.route`).
struct ConnectionSettingsSection: View {
    @AppStorage(AppSettings.separateConnectionKey) private var separate = true

    var body: some View {
        Section {
            Toggle("Use a separate connection for port forwards and files", isOn: $separate)
        } footer: {
            SettingsNote(
                "Keeps their traffic from slowing the picture. It signs in with your key or agent; a host that needs a password uses the session's connection."
            )
        }
        .onChange(of: separate) { AppConnections.route.setUsesSeparate(separate) }
    }
}
