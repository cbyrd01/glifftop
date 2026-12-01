public import Foundation
import Synchronization

/// Runs a batch's macros one at a time, in order, reporting each result as it comes. A failure
/// doesn't stop the next. Once the task is cancelled, the run going on ends "Stopped" (the
/// runner's cancel), and the rest are reported "Stopped" without starting. `stop(runID:)` ends
/// one run the same way, or keeps it from starting, and the batch goes on.
public struct MacroSequence: Sendable {
    private let start: @Sendable (Macro, MacroContext, MacroAccess) async -> MacroRun
    private let stops = Stops()

    public init(runner: MacroRunner) {
        start = { await runner.run($0, context: $1, access: $2) }
    }

    init(run: @escaping @Sendable (Macro, MacroContext, MacroAccess) async -> MacroRun) {
        start = run
    }

    /// Runs `batch`: `started` says each run's start, as it starts; `report`, each result.
    public func run(
        _ batch: MacroBatch, started: (UUID) async -> Void = { _ in }, report: (UUID, MacroRun) async -> Void
    ) async {
        for request in batch.requests {
            let run =
                Task.isCancelled
                ? nil
                : await stops.run(request.runID) {
                    await started(request.runID)
                } body: { [start] in
                    await start(request.macro, request.context, request.access)
                }
            await report(request.runID, run ?? MacroRun(result: .stopped, duration: .zero, mayHaveRun: false))
        }
    }

    /// Connection Info's Stop: run `runID` ends "Stopped", or never starts.
    public func stop(runID: UUID) { stops.stop(runID) }
}

/// The runs going on, each in a task of its own so one can be cancelled, and the ones stopped
/// before their turn.
private final class Stops: Sendable {
    private let state = Mutex<(running: [UUID: Task<MacroRun, Never>], stopped: Set<UUID>)>(([:], []))

    func stop(_ id: UUID) {
        let task = state.withLock { state in
            state.stopped.insert(id)
            return state.running[id]
        }
        task?.cancel()
    }

    /// `body`'s run, cancelled by the caller's cancel or by `stop(id)`; nil, never started, when
    /// `id` was stopped before its turn.
    func run(
        _ id: UUID, started: () async -> Void, body: @escaping @Sendable () async -> MacroRun
    ) async -> MacroRun? {
        let task: Task<MacroRun, Never>? = state.withLock { state in
            guard state.stopped.remove(id) == nil else { return nil }
            let task = Task { await body() }
            state.running[id] = task
            return task
        }
        guard let task else { return nil }
        await started()
        let run = await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        state.withLock { state in
            state.running[id] = nil
            state.stopped.remove(id)
        }
        return run
    }
}
