public import Foundation

/// Runs a batch's macros one at a time, in order, reporting each result as it comes. A failure
/// doesn't stop the next. Once the task is cancelled, the run going on ends "Stopped" (the
/// runner's cancel), and the rest are reported "Stopped" without starting.
public struct MacroSequence: Sendable {
    private let start: @Sendable (Macro, MacroContext, MacroAccess) async -> MacroRun

    public init(runner: MacroRunner) {
        start = { await runner.run($0, context: $1, access: $2) }
    }

    init(run: @escaping @Sendable (Macro, MacroContext, MacroAccess) async -> MacroRun) {
        start = run
    }

    public func run(_ batch: MacroBatch, report: (UUID, MacroRun) async -> Void) async {
        for request in batch.requests {
            let run =
                Task.isCancelled
                ? MacroRun(result: .stopped, duration: .zero)
                : await start(request.macro, request.context, request.access)
            await report(request.runID, run)
        }
    }
}
