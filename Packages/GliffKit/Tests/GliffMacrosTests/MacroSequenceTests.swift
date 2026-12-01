import Foundation
import GliffTransport
import Synchronization
import Testing

@testable import GliffMacros

/// A batch's runs, one at a time, and Connection Info's Stop of one.
@Suite(.timeLimit(.minutes(1))) struct MacroSequenceTests {
    private let fixture = MacroSessionFixture()

    private func batch(_ names: [String]) throws -> MacroBatch {
        let context = MacroContext.preview(for: .ready, screen: .virtual)
        let requests = names.map {
            MacroRequest(
                runID: UUID(), macro: fixture.macro($0, .ready), context: context,
                access: MacroAccess(opening: false))
        }
        return MacroBatch(id: UUID(), requests: requests)
    }

    @Test func runsInListOrder() async throws {
        let started = Mutex<[String]>([])
        let sequence = MacroSequence { macro, _, _ in
            started.withLock { $0.append(macro.name) }
            return MacroRun(result: .exited(0), duration: .zero)
        }
        let batch = try batch(["A", "B", "C"])
        var reported: [UUID] = []
        await sequence.run(batch) { id, _ in reported.append(id) }
        #expect(started.withLock { $0 } == ["A", "B", "C"])
        #expect(reported == batch.requests.map(\.runID))
    }

    @Test func eachRunSaysWhenItStartsAndOneStoppedBeforeItsTurnNever() async throws {
        let sequence = MacroSequence { _, _, _ in MacroRun(result: .exited(0), duration: .zero) }
        let batch = try batch(["A", "B", "C"])
        let ids = batch.requests.map(\.runID)
        sequence.stop(runID: ids[1])
        var events: [String] = []
        await sequence.run(batch) { id in
            events.append("start \(ids.firstIndex(of: id) ?? -1)")
        } report: { id, _ in
            events.append("end \(ids.firstIndex(of: id) ?? -1)")
        }
        #expect(events == ["start 0", "end 0", "end 1", "start 2", "end 2"])
    }

    @Test func aFailureDoesntStopTheNext() async throws {
        let sequence = MacroSequence { macro, _, _ in
            MacroRun(result: macro.name == "A" ? .exited(1) : .exited(0), duration: .zero)
        }
        var results: [MacroResult] = []
        await sequence.run(try batch(["A", "B"])) { _, run in results.append(run.result) }
        #expect(results == [.exited(1), .exited(0)])
    }

    @Test func cancelStopsTheCurrentAndRunsNoMore() async throws {
        let started = Mutex<[String]>([])
        let sequence = MacroSequence { macro, _, _ in
            started.withLock { $0.append(macro.name) }
            while !Task.isCancelled { await Task.yield() }
            return MacroRun(result: .stopped, duration: .zero)
        }
        let batch = try batch(["A", "B", "C"])
        let results = Mutex<[MacroResult]>([])
        let task = Task {
            await sequence.run(batch) { _, run in results.withLock { $0.append(run.result) } }
        }
        while started.withLock({ $0.isEmpty }) { await Task.yield() }
        task.cancel()
        await task.value
        #expect(started.withLock { $0 } == ["A"])
        #expect(results.withLock { $0 } == [.stopped, .stopped, .stopped])
    }

    @Test func stoppingARunEndsOnlyThatOne() async throws {
        let started = Mutex<[String]>([])
        let sequence = MacroSequence { macro, _, _ in
            started.withLock { $0.append(macro.name) }
            guard macro.name == "A" else { return MacroRun(result: .exited(0), duration: .zero) }
            while !Task.isCancelled { await Task.yield() }
            return MacroRun(result: .stopped, duration: .zero)
        }
        let batch = try batch(["A", "B"])
        let results = Mutex<[MacroResult]>([])
        let task = Task {
            await sequence.run(batch) { _, run in results.withLock { $0.append(run.result) } }
        }
        while started.withLock({ $0.isEmpty }) { await Task.yield() }
        sequence.stop(runID: batch.requests[0].runID)
        await task.value
        #expect(started.withLock { $0 } == ["A", "B"])
        #expect(results.withLock { $0 } == [.stopped, .exited(0)])
    }

    @Test func aRunStoppedBeforeItsTurnNeverStarts() async throws {
        let started = Mutex<[String]>([])
        let sequence = MacroSequence { macro, _, _ in
            started.withLock { $0.append(macro.name) }
            return MacroRun(result: .exited(0), duration: .zero)
        }
        let batch = try batch(["B", "C"])
        sequence.stop(runID: batch.requests[1].runID)
        var results: [MacroResult] = []
        var mayHaveRun: [Bool] = []
        await sequence.run(batch) { _, run in
            results.append(run.result)
            mayHaveRun.append(run.mayHaveRun)
        }
        #expect(started.withLock { $0 } == ["B"])
        #expect(results == [.exited(0), .stopped])
        #expect(mayHaveRun == [true, false])
    }
}
