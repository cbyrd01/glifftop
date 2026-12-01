import Foundation
import GliffFiles
import UniformTypeIdentifiers

/// A Files window's actions: New Folder, Rename, Upload…, Download, drags in and out, and the
/// question before the window closes. Delete, Move and Duplicate aren't offered.
extension FilesModel {
    /// Makes "untitled folder" (or the first free " 2"…) in the folder shown, and starts
    /// editing its name.
    func newFolder() {
        guard let folder else { return }
        Task {
            do throws(FilesError) {
                let made = try await once { session async throws(FilesError) in
                    try await FolderActions.newFolder(in: folder, on: session)
                }
                guard self.folder == folder else { return }
                reload(selecting: made.name)
                renaming = made.name
            } catch {
                report(error)
            }
        }
    }

    /// Renames `row` to `name`; a taken name fails, never replacing.
    func rename(_ row: FilesRow, to name: String) {
        renaming = nil
        guard name != row.name, !name.isEmpty else { return }
        Task {
            do throws(FilesError) {
                let renamed = try await once { [path = row.path] session async throws(FilesError) in
                    try await FolderActions.rename(path, to: name, on: session)
                }
                reload(selecting: renamed.name)
            } catch {
                report(error)
            }
        }
    }

    /// Uploads `urls` into `destination` (the folder shown when nil), asking in this window
    /// about each name taken; the folder is listed again once the batch ends.
    func upload(_ urls: [URL], into destination: RemotePath? = nil) {
        guard let destination = destination ?? folder, !urls.isEmpty else { return }
        let request = TransferRequest.upload(urls, to: destination, clash: clashPolicy(into: destination))
        Task { [weak self, host, asker = signIn.queue] in
            guard let batch = await AppFiles.shared.enqueue(request, host: host, asker: asker) else { return }
            _ = await batch.progress.ended()
            if self?.folder == destination { self?.reload() }
        }
    }

    /// Asking in this window about each name taken in `destination`; Stop once it is gone.
    func clashPolicy(into destination: RemotePath) -> NameClashPolicy {
        let folderName = destination.shownName
        return .ask { [weak self] name, canReplace in
            await self?.ask(name: name, in: folderName, canReplace: canReplace) ?? ClashAnswer(.stop)
        }
    }

    /// Downloads the selected files and folders into this Mac's Downloads folder, each name
    /// taken there getting " 2".
    func download(_ ids: Set<FilesRow.ID>? = nil) {
        let paths = downloadable(ids).map(\.path)
        guard !paths.isEmpty else { return }
        let (host, asker) = (host, signIn.queue)
        Task {
            await AppFiles.shared.enqueue(.download(paths, to: .downloadsDirectory), host: host, asker: asker)
        }
    }

    /// A row dragged out: a file promise that downloads when it drops (`RemoteItemDrag`).
    func drag(_ row: FilesRow) -> RemoteItemDrag {
        RemoteItemDrag(
            path: row.path, name: row.name, isFolder: row.isFolder, canDownload: row.entry.canDownload,
            host: host, asker: signIn.queue)
    }

    /// Asks about a name taken in the upload's folder, one question at a time, in turn; a
    /// cancelled batch's question is answered Stop and taken away, and so is one asked once the
    /// window has closed.
    private func ask(name: String, in folder: String, canReplace: Bool) async -> ClashAnswer {
        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                var answered = false
                let question = ClashQuestion(id: id, name: name, folder: folder, canReplace: canReplace) {
                    [weak self] answer in
                    // A second click before the sheet goes is ignored.
                    guard !answered else { return }
                    answered = true
                    continuation.resume(returning: answer)
                    self?.askNext(after: id)
                }
                if Task.isCancelled || !isOpen {
                    question.answer(ClashAnswer(.stop))
                } else if clash == nil {
                    clash = question
                } else {
                    waitingClashes.append(question)
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.withdraw(id) }
        }
    }

    /// The question `id` was answered: the next one waiting is asked.
    private func askNext(after id: UUID) {
        waitingClashes.removeAll { $0.id == id }
        guard clash?.id == id else { return }
        clash = waitingClashes.isEmpty ? nil : waitingClashes.removeFirst()
    }

    /// A cancelled batch's question, asked or waiting, is answered Stop.
    private func withdraw(_ id: UUID) {
        let question = clash?.id == id ? clash : waitingClashes.first { $0.id == id }
        question?.answer(ClashAnswer(.stop))
    }

    /// The window is closing: every question, asked or waiting, is answered Stop.
    func stopAsking() {
        let questions = [clash].compactMap(\.self) + waitingClashes
        (clash, waitingClashes) = (nil, [])
        for question in questions { question.answer(ClashAnswer(.stop)) }
    }

    private func report(_ error: FilesError) {
        guard error != .cancelled else { return }
        if error.isLinkLost {
            fail(error)
        } else {
            actionFailure = error.message(host: host)
        }
    }

    // MARK: Closing

    /// The question before the window closes while a transfer to the host runs, or nil.
    var closeQuestion: String? {
        AppFiles.shared.hasWork(host: host) ? "Stop the transfer to \(host)?" : nil
    }

    /// Stop and Close: every batch to the host is cancelled, given a few seconds to clean up.
    func stopTransfers() async { await AppFiles.shared.cancelAll(host: host) }
}
