import Foundation
import GliffFiles
import GliffTransport
import Observation
import SwiftUI
import Synchronization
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
///   the next launch. An item dragged out to Finder is downloaded into such a folder, kept
///   until the app quits.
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
    /// The hosts whose Files window brings its Transfers list to the front as it opens or
    /// comes forward.
    var showsTransfers: Set<String> = []
    /// Each batch's tries again, so a line that stopped following an ended try follows the next.
    private(set) var tries: [TransferBatch.ID: Int] = [:]
    /// Opens a host's Files window; set by the first window to appear (`filesWindowOpener()`).
    @ObservationIgnored var openWindow: ((FilesWindowRequest) -> Void)?

    /// Each drop's folder of received promise files, watched while one's batch waits or runs.
    @ObservationIgnored private var promiseFolders: [TransferBatch.ID: URL] = [:]
    /// The folders of items dragged out, each with when it was handed over, kept while the
    /// system may still copy from them (`keep`).
    @ObservationIgnored private var draggedOut: [URL: ContinuousClock.Instant] = [:]
    /// Each drag out's one download: the system may ask a drag for its file more than once, and
    /// again as the app quits, when a drag never asked for gets none.
    @ObservationIgnored private var dragsOut: [UUID: Task<URL, any Error>] = [:]
    /// Set as the app quits; read off the main actor too, since the system asks a drag's
    /// promise for its file while terminating, with the main thread waiting on the answer.
    nonisolated static let quitting = Atomic(false)
    private var quitting: Bool { Self.quitting.load(ordering: .relaxed) }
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
    /// folder the promised ones were received into. A window closed meanwhile shows the batch
    /// in the host's Files window, as one closed during its batch does.
    func drop(_ urls: [URL], promises: URL?, from model: SessionModel) {
        guard let target = model.destination, !urls.isEmpty else {
            if let promises { discardPromiseFolder(promises) }
            return
        }
        let (window, host, asker) = (ObjectIdentifier(model), target.value, model.signIn.queue)
        Task { [weak model] in
            guard
                let batch = await enqueue(
                    .uploadToDownloads(urls), host: host, asker: asker, promises: promises)
            else { return }
            guard let model, OpenSessions.shared.models.contains(where: { $0 === model }) else {
                return showTransfersIfWork(host: host)
            }
            (shown[window], dropHosts[window]) = (batch.id, host)
        }
    }

    /// Queues `request` to `host`, asking through `asker`: the batch, or nil for a host that
    /// can't be parsed. `promises` goes with the batch.
    @discardableResult
    func enqueue(_ request: TransferRequest, host: String, asker: SignInQueue?, promises: URL? = nil) async
        -> TransferBatch?
    {
        guard let files = files(for: host) else {
            if let promises { discardPromiseFolder(promises) }
            return nil
        }
        let batch = await files.enqueue(request, asker: asker)
        batches[host, default: []].append(batch)
        if let promises {
            promiseFolders[batch.id] = promises
            watchPromise(of: batch)
        }
        return batch
    }

    /// A Files window's row dragged out to Finder: downloaded into a promise folder of its own
    /// as the drag drops, and returned for the system to copy. Cancelling the drop cancels the
    /// batch; one that fails or is cancelled starts again if asked again.
    func dragOut(_ drag: UUID, _ path: RemotePath, host: String, asker: SignInQueue) async throws -> URL {
        let download: Task<URL, any Error>
        if let started = dragsOut[drag] {
            download = started
        } else {
            guard !quitting else { throw CocoaError(.userCancelled) }
            download = Task { try await self.download(drag, path, host: host, asker: asker) }
            dragsOut[drag] = download
        }
        do {
            return try await withTaskCancellationHandler {
                try await download.value
            } onCancel: {
                download.cancel()
            }
        } catch {
            if dragsOut[drag] == download { dragsOut[drag] = nil }
            throw error
        }
    }

    private func download(_ drag: UUID, _ path: RemotePath, host: String, asker: SignInQueue) async throws
        -> URL
    {
        guard let promises = await makePromiseFolder() else { throw CocoaError(.fileWriteUnknown) }
        var kept = false
        defer { if !kept { discardPromiseFolder(promises) } }
        let folder = promises.appending(path: "Finder", directoryHint: .isDirectory)
        guard !quitting, (try? LocalFiles.makeTemporaryFolder(at: folder)) != nil,
            let batch = await enqueue(.download([path], to: folder), host: host, asker: asker)
        else { throw CocoaError(.fileWriteUnknown) }
        let state = await withTaskCancellationHandler {
            await batch.progress.ended()
        } onCancel: {
            Task { @MainActor in AppFiles.shared.cancel(batch, host: host) }
        }
        switch state {
        case .finished:
            guard !quitting, let name = (try? LocalFiles.names(in: folder))?.first else {
                throw CocoaError(.fileReadNoSuchFile)
            }
            kept = true
            keep(promises, for: drag)
            return folder.appending(path: name)
        case .failed(let error):
            // Finder says it failed; Try Again would copy into the folder about to go.
            dismiss(batch, host: host)
            throw CocoaError(
                .fileReadUnknown, userInfo: [NSLocalizedDescriptionKey: error.message(host: host)])
        case .queued, .running:
            // The drop was cancelled: the folder goes once the batch has stopped writing to it,
            // waited for outside this cancelled task.
            await Task { await self.cancel([(batch, host)]) }.value
            throw CocoaError(.userCancelled)
        case .cancelled:
            throw CocoaError(.userCancelled)
        }
    }

    /// Keeps a dragged-out item's folder 5 minutes, as the system doesn't tell when its copy
    /// from it ends; then the folder goes, and the drag with it.
    private func keep(_ folder: URL, for drag: UUID) {
        draggedOut[folder] = .now
        Task {
            try? await Task.sleep(for: .seconds(300))
            dragsOut[drag] = nil
            if draggedOut.removeValue(forKey: folder) != nil { await ledger.removeLocal(folder) }
        }
    }

    /// Cancels every batch to `host` and gives them up to 5 s to clean up there.
    func cancelAll(host: String) async { await cancel(pending(on: [host])) }

    /// Cancels `pending` and waits until each has ended, or 5 s have passed.
    private func cancel(_ pending: [(batch: TransferBatch, host: String)]) async {
        for (batch, host) in pending { cancel(batch, host: host) }
        let progresses = pending.map(\.batch.progress)
        await withTaskGroup { group in
            group.addTask {
                for progress in progresses { _ = await progress.ended() }
            }
            group.addTask { try? await Task.sleep(for: .seconds(5)) }
            await group.next()
            group.cancelAll()
        }
    }

    private func pending(on hosts: some Sequence<String>) -> [(batch: TransferBatch, host: String)] {
        hosts.flatMap { host in
            (batches[host] ?? []).filter(\.progress.counts.state.isPending).map { ($0, host) }
        }
    }

    func cancel(_ batch: TransferBatch, host: String) {
        guard let files = files(for: host) else { return }
        Task { await files.cancel(batch.id) }
    }

    /// Tries a failed batch again, asking its sign-in questions through `asker`, else through
    /// any session window to the host; an upload that asks about taken names asks as `clash`
    /// does.
    func retry(_ batch: TransferBatch, host: String, asker: SignInQueue?, clash: NameClashPolicy) {
        guard let files = files(for: host) else { return }
        let asker =
            asker ?? OpenSessions.shared.models.first { $0.destination?.value == host }?.signIn.queue
        Task {
            guard await files.retry(batch.id, asker: asker, clash: clash) else { return }
            tries[batch.id, default: 0] += 1
            if promiseFolders[batch.id] != nil { watchPromise(of: batch) }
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

    func files(for host: String) -> HostFiles? {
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
    var hostsWithWork: [String] { batches.keys.filter(hasWork(host:)).sorted() }

    /// Whether `host` has a batch queued or running.
    func hasWork(host: String) -> Bool {
        batches[host]?.contains { $0.progress.counts.state.isPending } == true
    }

    /// Opens `host`'s Files window.
    func showFiles(host: String, transfers: Bool = false) {
        if transfers { showsTransfers.insert(host) }
        openWindow?(FilesWindowRequest(host: host))
    }

    /// `model`'s window closed: its drops lose their window, and while its host (the one it last
    /// dropped onto, after a Disconnect) has work, that host's Files window opens.
    func windowClosed(_ model: SessionModel) {
        let window = ObjectIdentifier(model)
        shown[window] = nil
        let host = model.destination?.value ?? dropHosts[window]
        dropHosts[window] = nil
        if let host { showTransfersIfWork(host: host) }
    }

    /// A window to `host` closed: its Transfers show in the host's Files window while it has
    /// work.
    private func showTransfersIfWork(host: String) {
        if hasWork(host: host) { showFiles(host: host, transfers: true) }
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

    /// Once `batch`'s try ends: its promise folder goes if it finished or was cancelled; a
    /// failed one's stays for Try Again (which watches anew) or Dismiss.
    private func watchPromise(of batch: TransferBatch) {
        Task {
            if case .failed = await batch.progress.ended() { return }
            if let folder = promiseFolders.removeValue(forKey: batch.id) { discardPromiseFolder(folder) }
        }
    }

    /// Removes a promise folder and what it holds, off the main actor.
    func discardPromiseFolder(_ folder: URL) {
        Task { await ledger.removeLocal(folder) }
    }

    /// Quitting: every batch is cancelled and given a few seconds to clean up on its host; then
    /// the promise folders go, but for a dragged-out item's of the last minute, which the system
    /// may still be copying from: the next launch's ledger pass removes that.
    func quit() async {
        Self.quitting.store(true, ordering: .relaxed)
        await cancel(pending(on: batches.keys))
        await spare?.value
        let settled = draggedOut.filter { $0.value.duration(to: .now) > .seconds(60) }.map(\.key)
        let folders =
            Array(promiseFolders.values) + settled + [takePromiseFolder()].compactMap(\.self)
        (promiseFolders, draggedOut) = ([:], [:])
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
