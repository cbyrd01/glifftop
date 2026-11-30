import GliffMachines
import GliffSession
import SwiftUI

/// Connection Info (⌘I, the toolbar's ⓘ): the live numbers and the stream, in a popover, and
/// this connection's macro runs. Showing it clears the toolbar's failure badge.
struct ConnectionInfoView: View {
    let model: SessionModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let picture = model.picture {
                StatsView(host: model.host, stream: picture.stream, stats: model.snapshot.stats)
            } else {
                Text("No picture yet.")
                    .foregroundStyle(.secondary)
            }
            if !model.macros.runs.isEmpty {
                Divider()
                MacroInfoView(macros: model.macros, machineID: model.machine?.id)
            }
        }
        .padding(16)
        .onAppear(perform: model.macros.sawFailures)
        .onDisappear(perform: model.macros.sawFailures)
    }
}
