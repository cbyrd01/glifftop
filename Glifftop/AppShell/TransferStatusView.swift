import GliffFiles
import SwiftUI

/// One batch's line with its button, compact for the toolbar, the status bar and the Transfers
/// list: Cancel while it waits or runs (a run is reported after its first second), Show in Files
/// once finished (for 3 s; the list's has Dismiss instead), and Try Again and Dismiss while it
/// has failed; a cancelled one is dismissed. Polled while it waits or runs, as the clipboard's
/// read is; a try again follows anew. No glass of its own.
struct TransferStatusView: View {
    let batch: TransferBatch?
    let host: String
    /// The session window whose sign-in questions a try again asks.
    let model: SessionModel?
    /// The Files window whose sign-in and name questions a try again asks.
    var files: FilesModel? = nil
    /// Space before it while shown (none while hidden).
    var leading: CGFloat = 0
    /// The Transfers list keeps a finished line.
    var keepsFinished = false

    @State private var line: TransferLine?

    /// What the line follows: the batch, and its tries again.
    private struct Followed: Hashable {
        let batch: TransferBatch.ID?
        let tries: Int
    }

    var body: some View {
        ZStack {
            if let batch, let line {
                row(batch, line)
                    .padding(.leading, leading)
                    .transition(.opacity)
            }
        }
        .task(id: Followed(batch: batch?.id, tries: batch.map { AppFiles.shared.tries[$0.id] ?? 0 } ?? 0)) {
            await follow()
        }
    }

    /// Reads the line every half second while the batch waits or runs, then once more. A run is
    /// shown from its first second seen here (its opening and planning count); a finished line is
    /// hidden after its 3 s, and a cancelled batch is dismissed. Cut short (the view went, or the
    /// batch changed), a finished line hasn't shown its 3 s.
    private func follow() async {
        guard let batch else {
            line = nil
            return
        }
        var running: ContinuousClock.Instant?
        while true {
            let state = batch.progress.counts.state
            if state == .running, running == nil { running = .now }
            let starting = state == .running && running.map { .now - $0 < .seconds(1) } == true
            line = starting ? nil : batch.line(host: host)
            guard state.isPending else { break }
            do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
        }
        switch batch.progress.counts.state {
        case .cancelled:
            AppFiles.shared.dismiss(batch, host: host)
        case .finished where !keepsFinished:
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            AppFiles.shared.hide(batch)
        default:
            break
        }
    }

    private func dismissButton(_ batch: TransferBatch) -> some View {
        Button("Dismiss", systemImage: "xmark") { AppFiles.shared.dismiss(batch, host: host) }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
    }

    private func row(_ batch: TransferBatch, _ line: TransferLine) -> some View {
        HStack(spacing: 8) {
            if line.action == .cancel {
                ProgressView().controlSize(.small)
            }
            Text(line.text)
                .lineLimit(1)
                .truncationMode(.middle)
            switch line.action {
            case .cancel:
                Button("Cancel") { AppFiles.shared.cancel(batch, host: host) }
            case .showInFiles:
                if keepsFinished {
                    dismissButton(batch)
                } else {
                    Button("Show in Files") { AppFiles.shared.showFiles(host: host, transfers: true) }
                }
            case .tryAgain:
                Button("Try Again") {
                    AppFiles.shared.retry(
                        batch, host: host, asker: (model?.signIn ?? files?.signIn)?.queue, clash: clash(batch)
                    )
                }
                dismissButton(batch)
            }
        }
        .controlSize(.small)
    }

    /// For an upload into a folder, the Files window's asking; otherwise each name taken is kept.
    private func clash(_ batch: TransferBatch) -> NameClashPolicy {
        guard let files, case .upload(_, let destination, _) = batch.request else { return .keepBoth }
        return files.clashPolicy(into: destination)
    }
}

/// A session window's newest drop that it still shows, read here so that only this view
/// follows `AppFiles`.
struct WindowTransferStatus: View {
    let model: SessionModel
    var leading: CGFloat = 0

    var body: some View {
        TransferStatusView(batch: model.shownTransfer, host: model.host, model: model, leading: leading)
    }
}
