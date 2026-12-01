public import Foundation
public import GliffTransport

/// The host's queue: one batch at a time, in order, each a user of the channel while it is
/// queued or running; browsing requests go between its requests. The activity is held while
/// any batch is queued or running. Each try first removes the host's leftovers (every
/// temporary the ledger holds for it: a failed try's included), then starts the top-level
/// items earlier tries didn't finish over.
extension HostFiles {
    /// The batches queued, running and ended, in order.
    public var transfers: [TransferBatch] { queue.map(\.batch) }

    /// Whether a batch is queued or running.
    public var hasWork: Bool { queue.contains { $0.user != nil } }

    /// Queues `request`; `asker` answers a sign-in its channel needs.
    public func enqueue(_ request: TransferRequest, asker: (any SignInAsker)?) -> TransferBatch {
        let batch = TransferBatch(request: request)
        queue.append(QueuedBatch(batch: batch, user: join(asker: asker)))
        startNext()
        return batch
    }

    /// Stops the batch: the running one at its next request, a queued one at once.
    public func cancel(_ id: TransferBatch.ID) async {
        if running?.id == id {
            running?.task.cancel()
        } else if let index = index(id), let user = queue[index].user {
            (queue[index].user, queue[index].cutOff) = (nil, nil)
            queue[index].batch.progress.set(.cancelled)
            await leave(user)
            updateActivity()
        }
    }

    /// Queues a failed batch again. `asker` and `clash` are the window that tries again: it
    /// answers a sign-in the batch needs and, for an upload that asks, a taken name (an upload
    /// that keeps both still does). False, changing nothing, for a batch that isn't failed or
    /// isn't queued here.
    @discardableResult
    public func retry(
        _ id: TransferBatch.ID, asker: (any SignInAsker)?, clash: NameClashPolicy = .keepBoth
    ) -> Bool {
        guard let index = index(id), case .failed = queue[index].batch.progress.counts.state else {
            return false
        }
        queue[index].user = join(asker: asker)
        if case .ask = queue[index].clash { queue[index].clash = clash }
        queue[index].batch.progress.set(.queued)
        startNext()
        return true
    }

    /// Takes an ended batch off the list and, when connected with no try running, removes the
    /// host's leftovers; otherwise the next try or session does.
    public func dismiss(_ id: TransferBatch.ID) async {
        guard let index = index(id), queue[index].user == nil else { return }
        queue.remove(at: index)
        guard running == nil, let session, await !session.isEnded else { return }
        let leftovers = await leftovers()
        // A try that starts from here on records nothing it hasn't fetched a session for.
        guard running == nil else { return }
        await RemoteLeftovers.remove(leftovers, on: session, ledger: ledger)
    }

    func index(_ id: TransferBatch.ID) -> Int? { queue.firstIndex { $0.batch.id == id } }

    /// The temporaries of a RENAME in cut off, which the batch's next try looks at first.
    var cutOffs: Set<LedgerEntry> { Set(queue.compactMap(\.cutOff)) }

    /// The host's leftovers: every temporary the ledger holds for it but the cut-off ones.
    func leftovers() async -> [LedgerEntry] { await ledger.remoteEntries(for: host, except: cutOffs) }

    /// Starts the first queued batch when none is running.
    func startNext() {
        if running == nil, let old = reroute() { Task { await old.close() } }
        if running == nil,
            let next = queue.first(where: { $0.batch.progress.counts.state == .queued && $0.user != nil }),
            let user = next.user
        {
            next.batch.progress.restart()
            running = (next.batch.id, Task { await self.run(next, as: user) })
        }
        updateActivity()
    }

    private func updateActivity() {
        if hasWork, activityToken == nil {
            activityToken = activity.begin()
        } else if !hasWork, let token = activityToken {
            activity.end(token)
            activityToken = nil
        }
    }

    /// One try of the batch.
    private func run(_ entry: QueuedBatch, as user: FilesUser) async {
        let id = entry.batch.id
        let state: TransferState
        do throws(FilesError) {
            try await attempt(entry, as: user)
            state = .finished
        } catch .cancelled {
            state = .cancelled
        } catch {
            state = .failed(error)
        }
        if let index = self.index(id) {
            queue[index].done += entry.batch.progress.counts.topLevelDone
            queue[index].user = nil
            // Only a failed batch is tried again, from its plan; another's cut-off temporary is a
            // leftover.
            switch state {
            case .failed:
                queue[index].cutOff = entry.batch.progress.cutOffTemporary ?? queue[index].cutOff
            default:
                (queue[index].plan, queue[index].cutOff) = (nil, nil)
            }
        }
        entry.batch.progress.set(state)
        running = nil
        startNext()
        await leave(user)
    }

    /// Off the actor: planning walks this Mac's folders.
    private nonisolated func attempt(_ entry: QueuedBatch, as user: FilesUser) async throws(FilesError) {
        let session = try await session(for: user)
        var entry = entry
        if let cutOff = entry.cutOff, case .remote(_, let temporary, _) = cutOff {
            // Its temporary gone, the RENAME was carried out: the item is in place.
            let committed = try await session.existing(temporary.raw) == nil
            if committed {
                entry.done += 1
                await ledger.forget(cutOff)
            }
            await settle(entry.batch.id, done: entry.done)
        }
        await RemoteLeftovers.remove(await leftovers(), on: session, ledger: ledger)
        let plan: QueuedBatch.Plan
        if let planned = entry.plan {
            plan = planned
        } else {
            plan = try await Self.plan(entry.batch.request, on: session, downloads: await folders?.downloads)
            await keep(plan, for: entry.batch.id)
        }
        let progress = entry.batch.progress
        switch plan {
        case .upload(let plan):
            let rest = plan.droppingTopLevel(entry.done)
            progress.begin(rest, into: plan.destination.shownName)
            try await Upload(
                session: session, host: host, ledger: ledger, pipeline: pipeline, progress: progress,
                clash: entry.clash
            ).run(rest)
        case .download(let plan):
            let rest = plan.droppingTopLevel(entry.done)
            progress.begin(rest, into: plan.destination.lastPathComponent)
            try await Download(session: session, ledger: ledger, pipeline: pipeline, progress: progress).run(
                rest)
        }
    }

    /// `downloads` is the host's, read as the session opened; without it a drop has nowhere to go.
    private static func plan(
        _ request: TransferRequest, on session: SFTPSession, downloads: RemotePath?
    ) async throws(FilesError) -> QueuedBatch.Plan {
        switch request {
        case .upload(let urls, let destination, _):
            .upload(try UploadPlan.upload(urls, to: destination))
        case .uploadToDownloads(let urls):
            if let downloads { .upload(try UploadPlan.upload(urls, to: downloads)) } else { throw .failure }
        case .download(let paths, let destination):
            .download(try await DownloadPlan.download(paths, on: session, to: destination))
        }
    }

    /// The next try has looked at a cut-off RENAME's temporary: the leftover passes may take it.
    private func settle(_ id: TransferBatch.ID, done: Int) {
        if let index = index(id) { (queue[index].cutOff, queue[index].done) = (nil, done) }
    }

    private func keep(_ plan: QueuedBatch.Plan, for id: TransferBatch.ID) {
        if let index = index(id) { queue[index].plan = plan }
    }
}
