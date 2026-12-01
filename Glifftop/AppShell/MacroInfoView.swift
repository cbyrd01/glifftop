import Foundation
import GliffMacros
import SwiftUI

/// Connection Info's Macros (spec 7.4): each macro run this connection, its latest run, with
/// its result's words and time (never output), Stop while it waits or runs, and Show Log.
struct MacroInfoView: View {
    let macros: MacroController
    let machineID: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Macros")
                .font(.headline)
            ForEach(macros.latestRuns) { row in
                HStack(spacing: 8) {
                    let look = row.look
                    Image(systemName: look.symbol)
                        .foregroundStyle(look.tint)
                    Text(row.name)
                    Spacer(minLength: 12)
                    if let ended = row.ended {
                        Text("\(ended.result.words), \(ended.time)")
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else {
                        if let started = row.started {
                            TimelineView(.periodic(from: started, by: 1)) { context in
                                Text("running, \(Int(context.date.timeIntervalSince(started))) s")
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                        } else {
                            Text("waiting")
                                .foregroundStyle(.secondary)
                        }
                        Button("Stop") { macros.stop(runID: row.id) }
                    }
                }
                .accessibilityElement(children: .combine)
            }
            if let machineID {
                HStack {
                    Spacer()
                    MacroLogButton(machineID: machineID)
                }
            }
        }
    }
}

extension MacroRunRow {
    /// Running, succeeded, failed, or neither (such as Stopped).
    fileprivate var look: (symbol: String, tint: Color) {
        guard let result = ended?.result else { return ("ellipsis.circle", .secondary) }
        if result.isSuccess { return ("checkmark.circle", .green) }
        return result.countsAsFailure ? ("exclamationmark.circle", .red) : ("minus.circle", .secondary)
    }
}

/// Show Log: the machine's macro log in the app that opens `.log` files; "No runs yet" when it
/// has none.
struct MacroLogButton: View {
    let machineID: UUID
    @State private var noLog = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        HStack {
            if noLog {
                Text("No runs yet")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Button("Show Log") {
                Task {
                    let url = await MacroEnvironment.logs.url(machineID: machineID)
                    noLog = url == nil
                    if let url { openURL(url) }
                }
            }
        }
    }
}
