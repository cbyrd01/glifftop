import SwiftUI

/// Settings ▸ Connection: reconnecting, which a new host or machine starts from, the separate
/// connection (`ConnectionSettingsSection`) and forwarding new ports (`PortsSettingsSection`).
struct ConnectionSettingsPane: View {
    @AppStorage(AppSettings.reconnectsKey) private var reconnects = true

    var body: some View {
        Form {
            Section {
                Toggle("Reconnect automatically", isOn: $reconnects)
            }
            ConnectionSettingsSection()
            PortsSettingsSection()
        }
        .settingsPaneStyle()
    }
}
