import GliffTransport
import SwiftUI

/// Settings' Connection: whether port forwards and files go on a separate connection to each
/// host (`AppSettings.usesSeparateConnection`); a change moves them (`AppConnections.route`).
struct ConnectionSettingsSection: View {
    @AppStorage(AppSettings.separateConnectionKey) private var separate = true

    var body: some View {
        Section("Connection") {
            Toggle("Use a separate connection for port forwards and files", isOn: $separate)
            Text(
                "Keeps their traffic from slowing the picture. The second connection signs in with your key or agent and never asks; a host that needs a password uses the session's connection."
            )
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .onChange(of: separate) { AppConnections.route.setUsesSeparate(separate) }
    }
}
