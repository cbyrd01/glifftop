import Foundation
import GliffFiles
import GliffTransport
import Observation
import SwiftUI
import os

/// The app's files: one `FilesRegistry` on the shared connections, its ledger in Application
/// Support, and every batch the app queued, by host as typed, the host's Files window being each
/// one's home.
///
/// - A host's batches run narrower while a session window to it has a picture: that follows
///   `OpenSessions` (`withObservationTracking`).
/// - A drop's files received from promises sit in a folder of their own, recorded in the ledger
///   before it is made, and removed when the batch finishes or is cancelled or dismissed (a
///   failed one keeps them for Try Again), or as the app quits; one a crash left is removed at
///   the next launch.
/// - Closing a session window while its host has work opens that host's Files window.
@Observable final class AppFiles {
    static let shared = AppFiles()

    private static let logger = Logger(subsystem: "io.github.cbyrd01.Glifftop", category: "files")

    @ObservationIgnored let registry: FilesRegistry
    @ObservationIgnored private let ledger: TemporaryLedger

    /// Each host's batches, oldest first, until dismissed.
    private(set) var batches: [String: [TransferBatch]] = [:]
    /// Each window's newest drop while it shows it there: a finished one stops after its 3 s.
    private var shown: [ObjectIdentifier: TransferBatch.ID] = [:]
    /// The host each window last dropped onto, kept after a Disconnect clears its destination.
    @ObservationIgnored private var dropHosts: [ObjectIdentifier: String] = [:]
    /// Each batch's tries again, so a line that stopped following an ended try follows the next.
    private(set) var tries: [TransferBatch.ID: Int] = [:]
    /// Opens a host's Files window; set by the first window to appear (`filesWindowOpener()`).
    @ObservationIgnored var openWindow: ((FilesWindowRequest) -> Void)?

    /// Each drop's folder of received promise files, watched while one's batch waits or runs.
    @ObservationIgnored private var promiseFolders: [TransferBatch.ID: URL] = [:]
    @ObservationIgnored private var watcher: Task<Void, Never>?
    /// The promise folder made ready as a drag comes over a picture, so the drop receives into
    /// it at once (`VideoNSView+Drop`), and the folder once it is.
    @ObservationIgnored private var spare: Task<Void, Never>?
    @ObservationIgnored private var spareFolder: URL?
    @ObservationIgnored private var started = false

    private init() {
        let folder = URL.applicationSupportDirectory.appending(
            path: Bundle.main.bundleIdentifier ?? "Glifftop", directoryHint: .isDirectory)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            Self.logger.error("no Application Support folder for the transfers ledger")
        }
        ledger = TemporaryLedger(store: FileLedgerStore(url: folder.appending(path: "transfers.json")))
        registry = FilesRegistry(connections: AppConnections.shared, ledger: ledger)
    }

    /// At launch: removes the local temporaries an earlier run left, and follows the windows'
    /// pictures from now on.
    func start() {
        guard !started else { return }
        started = true
        Task { await ledger.removeLocalLeftovers() }
        track()
    }

    // MARK: Queueing

    /// Copies `urls`, dropped on `model`'s picture, to its host's Downloads. `promises` is the
    /// folder the promised ones were received into.
    func drop(_ urls: [URL], promises: URL?, from model: SessionModel) {
        guard let target = model.destination, !urls.isEmpty else {
            if let promises { discardPromiseFolder(promises) }
            return
        }
        let files = registry.files(for: target)
        let (window, asker) = (ObjectIdentifier(model), model.signIn.queue)
        Task {
            let batch = await files.enqueue(.uploadToDownloads(urls), asker: asker)
            batches[files.host, default: []].append(batch)
            (shown[window], dropHosts[window]) = (batch.id, files.host)
            if let promises {
                promiseFolders[batch.id] = promises
                watchPromises()
            }
        }
    }

    func cancel(_ batch: TransferBatch, host: String) {
        guard let files = files(for: host) else { return }
        Task { await files.cancel(batch.id) }
    }

    /// Tries a failed batch again, asking through `model`'s window, else through any session
    /// window to the host.
    func retry(_ batch: TransferBatch, host: String, from model: SessionModel?) {
        guard let files = files(for: host) else { return }
        let window = model ?? OpenSessions.shared.models.first { $0.destination?.value == host }
        let asker = window?.signIn.queue
        Task {
            await files.retry(batch.id, asker: asker)
            tries[batch.id, default: 0] += 1
            watchPromises()
        }
    }

    /// Takes an ended batch off its host's list, and its promise folder with it.
    func dismiss(_ batch: TransferBatch, host: String) {
        guard let files = files(for: host) else { return }
        batches[host]?.removeAll { $0.id == batch.id }
        shown = shown.filter { $0.value != batch.id }
        tries[batch.id] = nil
        if let folder = promiseFolders.removeValue(forKey: batch.id) { discardPromiseFolder(folder) }
        Task { await files.dismiss(batch.id) }
    }

    /// A window's finished drop has shown its 3 s.
    func hide(_ batch: TransferBatch) { shown = shown.filter { $0.value != batch.id } }

    private func files(for host: String) -> HostFiles? {
        (try? SSHTarget(host)).map(registry.files(for:))
    }

    // MARK: What windows show

    /// The newest drop on `model`'s picture that it still shows.
    func shownBatch(for model: SessionModel) -> TransferBatch? {
        let window = ObjectIdentifier(model)
        guard let id = shown[window], let host = dropHosts[window] else { return nil }
        return batches[host]?.first { $0.id == id }
    }

    /// The hosts with a batch queued or running.
    var hostsWithWork: [String] {
        batches.filter { $0.value.contains { $0.progress.counts.state.isPending } }.keys.sorted()
    }

    /// Opens `host`'s Files window.
    func showFiles(host: String) { openWindow?(FilesWindowRequest(host: host)) }

    /// `model`'s window closed: its drops lose their window, and while its host (the one it last
    /// dropped onto, after a Disconnect) has work, that host's Files window opens.
    func windowClosed(_ model: SessionModel) {
        let window = ObjectIdentifier(model)
        shown[window] = nil
        let host = model.destination?.value ?? dropHosts[window]
        dropHosts[window] = nil
        guard let host, hostsWithWork.contains(host) else { return }
        showFiles(host: host)
    }

    // MARK: Promise folders

    /// Makes a promise folder ready for the drag over a picture, unless one is.
    func preparePromiseFolder() {
        guard spare == nil else { return }
        spare = Task {
            spareFolder = await makePromiseFolder()
            if spareFolder == nil { spare = nil }
        }
    }

    /// The promise folder made ready, if it is by now; the next drag makes another.
    func takePromiseFolder() -> URL? {
        guard let folder = spareFolder else { return nil }
        (spare, spareFolder) = (nil, nil)
        return folder
    }

    /// A promise folder (mode 0700), recorded in the ledger before it is made.
    func makePromiseFolder() async -> URL? {
        let parent = URL.temporaryDirectory.appending(path: "Glifftop Drops", directoryHint: .isDirectory)
        let folder = parent.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        do {
            try await ledger.record(.local(path: folder.path(percentEncoded: false)))
            try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
            try LocalFiles.makeTemporaryFolder(at: folder)
            return folder
        } catch {
            Self.logger.error("couldn't make a folder for a drop's promised files")
            return nil
        }
    }

    /// While a kept promise folder's batch waits or runs: each whose batch finished or was
    /// cancelled goes; a failed one's stays, unwatched, for Try Again (which watches anew) or
    /// Dismiss.
    private func watchPromises() {
        guard watcher == nil else { return }
        watcher = Task {
            while true {
                var pending = false
                for (id, folder) in promiseFolders {
                    switch state(of: id) {
                    case .queued, .running: pending = true
                    case .failed: break
                    case .finished, .cancelled, nil:
                        promiseFolders[id] = nil
                        discardPromiseFolder(folder)
                    }
                }
                guard pending else { break }
                try? await Task.sleep(for: .milliseconds(500))
            }
            watcher = nil
        }
    }

    private func state(of id: TransferBatch.ID) -> TransferState? {
        batches.values.joined().first { $0.id == id }?.progress.counts.state
    }

    /// Removes a promise folder and what it holds, off the main actor.
    func discardPromiseFolder(_ folder: URL) {
        Task { await ledger.removeLocal(folder) }
    }

    /// Quitting: every batch is cancelled and given a few seconds to clean up on its host; then
    /// the promise folders go.
    func quit() async {
        for (host, list) in batches {
            for batch in list where batch.progress.counts.state.isPending { cancel(batch, host: host) }
        }
        let deadline = ContinuousClock.now + .seconds(5)
        while !hostsWithWork.isEmpty, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(100))
        }
        await spare?.value
        let folders = Array(promiseFolders.values) + [takePromiseFolder()].compactMap(\.self)
        promiseFolders = [:]
        for folder in folders { await ledger.removeLocal(folder) }
    }

    // MARK: Streaming

    /// Each host's batches run narrower while a window to it has a picture: now, and again on
    /// the windows' next change.
    private func track() {
        let streaming = withObservationTracking {
            Set(OpenSessions.shared.models.filter(\.hasPicture).compactMap(\.destination?.value))
        } onChange: {
            Task { @MainActor in AppFiles.shared.track() }
        }
        registry.setStreaming(hosts: streaming)
    }
}

extension View {
    /// Lets `AppFiles` open a host's Files window from outside a view.
    func filesWindowOpener() -> some View { modifier(FilesWindowOpener()) }
}

private struct FilesWindowOpener: ViewModifier {
    @Environment(\.openWindow) private var openWindow

    func body(content: Content) -> some View {
        content.onAppear {
            guard AppFiles.shared.openWindow == nil else { return }
            AppFiles.shared.openWindow = { [openWindow] in openWindow(value: $0) }
        }
    }
}
