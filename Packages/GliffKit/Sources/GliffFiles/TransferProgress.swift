import Synchronization

/// Where a batch stands.
public enum TransferState: Equatable, Sendable {
    case queued
    case running
    case finished
    case failed(FilesError)
    case cancelled

    /// Queued or running: not yet ended.
    public var isPending: Bool {
        switch self {
        case .queued, .running: true
        case .finished, .failed, .cancelled: false
        }
    }
}

/// How far a batch has come, counted as it runs and read (polled) by whoever shows it, or
/// waited on to its end (`ended()`). Each try starts its counts afresh from what it has left
/// to do.
public final class TransferProgress: Sendable {
    public struct Counts: Equatable, Sendable {
        public var state = TransferState.queued
        public var itemsDone = 0
        public var itemsTotal = 0
        public var bytesDone: UInt64 = 0
        public var bytesTotal: UInt64 = 0
        /// Top-level items finished, in the plan's order: a later try starts after them.
        public var topLevelDone = 0
        /// Files that were no longer regular files when they were opened.
        public var specialsSkipped = 0
        /// Items given " 2" inside a batch's folder, as this Mac takes their names as one.
        public var renamed = 0
        /// When this try began running.
        public var started: ContinuousClock.Instant?
        /// The shown name of the folder this try copies into.
        public var destination: String?
        /// The shown name of the top-level item being copied, or the one that failed.
        public var current: String?
    }

    private let state: Mutex<Counts>
    /// Those waiting in `ended()`, by a number of their own. Taken before `state` when both are.
    private let waiters = Mutex(Waiters())
    /// The temporary of the item whose RENAME in a lost link cut off this try, if one was.
    private let cutOff = Mutex<LedgerEntry?>(nil)

    private struct Waiters {
        var next = 0
        var waiting: [Int: CheckedContinuation<TransferState, Never>] = [:]
    }

    /// A batch not yet planned.
    public init() { state = Mutex(Counts()) }

    public var counts: Counts { state.withLock { $0 } }

    /// Bytes a second since this try began; 0 before it has.
    public func rate(at now: ContinuousClock.Instant = .now) -> Double {
        let (bytes, started) = state.withLock { ($0.bytesDone, $0.started) }
        guard let started else { return 0 }
        let seconds = (now - started) / .seconds(1)
        return seconds > 0 ? Double(bytes) / seconds : 0
    }

    /// Waits until this try ends (finished, failed or cancelled), and says how; a waiter that
    /// is cancelled returns at once with the state as it stands.
    public func ended() async -> TransferState {
        let id = waiters.withLock { waiters in
            defer { waiters.next += 1 }
            return waiters.next
        }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                waiters.withLock { waiters in
                    let current = counts.state
                    if !current.isPending || Task.isCancelled {
                        continuation.resume(returning: current)
                    } else {
                        waiters.waiting[id] = continuation
                    }
                }
            }
        } onCancel: {
            waiters.withLock { $0.waiting.removeValue(forKey: id) }?.resume(returning: counts.state)
        }
    }

    /// A try starts: nothing done yet, its plan not yet known.
    func restart() {
        state.withLock { $0 = Counts(state: .running) }
        cutOff.withLock { $0 = nil }
    }

    /// A lost link cut off the RENAME in of the item at `temporary`: it may be in place.
    func cutOffCommit(_ temporary: LedgerEntry) { cutOff.withLock { $0 = temporary } }

    /// The temporary whose RENAME in a lost link cut off this try, if one was.
    var cutOffTemporary: LedgerEntry? { cutOff.withLock { $0 } }

    /// A try begins on `plan`, copying into the folder shown as `destination`: the counts
    /// start again from it.
    func begin<Source, Destination>(
        _ plan: TransferPlan<Source, Destination>, into destination: String? = nil
    ) {
        state.withLock { counts in
            counts = Counts(
                state: .running, itemsTotal: plan.items.count, bytesTotal: plan.totalBytes, started: .now,
                destination: destination)
        }
    }

    func set(_ state: TransferState) {
        self.state.withLock { $0.state = state }
        guard !state.isPending else { return }
        let woken = waiters.withLock { waiters in
            defer { waiters.waiting = [:] }
            return Array(waiters.waiting.values)
        }
        for waiter in woken { waiter.resume(returning: state) }
    }

    func add(bytes: UInt64) {
        state.withLock { counts in
            // A file that grew while it copied never takes the count past the plan's.
            counts.bytesDone = min(counts.bytesDone.saturatingAdding(bytes), counts.bytesTotal)
        }
    }

    func finishItem() { state.withLock { $0.itemsDone += 1 } }

    func startTopLevel(_ name: RemoteName?) { state.withLock { $0.current = name?.shown } }

    func finishTopLevel() { state.withLock { $0.topLevelDone += 1 } }

    func skipSpecial() { state.withLock { $0.specialsSkipped += 1 } }

    func rename() { state.withLock { $0.renamed += 1 } }
}
