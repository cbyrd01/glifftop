public import Foundation
import os

/// The macro logs' one writer: each change is done in the order it was asked for, one at a
/// time, on the store's own serial queue, so file work never holds a thread of the shared
/// concurrency pool. An entry is dated when it is taken. A failure is logged by kind and never
/// reaches the caller. Each write trims the file (`MacroLog.trim`); `trimAll()` trims every
/// file.
public final class MacroLogStore: Sendable {
    private static let logger = Logger(subsystem: "io.github.cbyrd01.Glifftop", category: "macros")

    private let queue = DispatchQueue(label: "io.github.cbyrd01.Glifftop.macro-logs")
    private let file: MacroLogFile
    private let now: @Sendable () -> Date

    /// `folder` holds the files (the app's is `~/Library/Logs/Glifftop/Macros`); `now` dates
    /// the entries and the trimming.
    public init(folder: URL, now: @escaping @Sendable () -> Date = Date.init) {
        (file, self.now) = (MacroLogFile(folder: folder), now)
    }

    /// Adds `entry`, dated now, to machine `machineID`'s log.
    public func append(_ entry: MacroLogEntry, machineID: UUID) {
        let date = now()
        perform { file, now throws(MacroFileError) in
            try file.rewrite(adding: MacroLog.format(entry, at: date), for: machineID, now: now)
        }
    }

    /// Trims every machine's log, as at launch.
    public func trimAll() {
        perform { file, now throws(MacroFileError) in try file.trimAll(now: now) }
    }

    /// Deletes machine `machineID`'s log.
    public func clear(machineID: UUID) {
        perform { file, _ throws(MacroFileError) in try file.delete(machineID) }
    }

    /// Deletes every machine's log.
    public func clearAll() {
        perform { file, _ throws(MacroFileError) in try file.deleteAll() }
    }

    /// Machine `machineID`'s log file once the changes asked for before are done; nil when it has
    /// none, or none that may be read.
    public func url(machineID: UUID) async -> URL? {
        await withCheckedContinuation { done in
            queue.async { [file] in
                done.resume(returning: file.exists(machineID) ? file.url(for: machineID) : nil)
            }
        }
    }

    /// Returns once everything asked for before it is done.
    public func flush() async {
        await withCheckedContinuation { done in queue.async { done.resume() } }
    }

    private func perform(_ work: @escaping @Sendable (MacroLogFile, Date) throws(MacroFileError) -> Void) {
        queue.async { [file, now] in
            do throws(MacroFileError) {
                try work(file, now())
            } catch {
                Self.logger.error("A macro log change failed: \(String(describing: error), privacy: .public)")
            }
        }
    }
}
