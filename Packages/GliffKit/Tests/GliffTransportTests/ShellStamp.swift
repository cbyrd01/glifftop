#if os(macOS)
    import Foundation
    import Testing

    /// A file a test's shell writes (`: > 'path'`) to mark a moment, such as its start or its exit,
    /// by the time the kernel gives the file: a test times from it instead of from the launch, which
    /// a busy machine can take seconds to reach. The file is removed with the stamp.
    final class ShellStamp {
        let path = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString).path

        /// The shell's command that marks the moment.
        var command: String { ": > '\(path)'" }

        /// Seconds since the shell marked the moment, by the wall clock: a clock stepped back in
        /// between fails here rather than passing a test as quick.
        func secondsSince() throws -> TimeInterval {
            let marked = try #require(
                try FileManager.default.attributesOfItem(atPath: path)[.modificationDate] as? Date)
            let seconds = Date.now.timeIntervalSince(marked)
            try #require(seconds >= 0, "the clock went back")
            return seconds
        }

        deinit { try? FileManager.default.removeItem(atPath: path) }
    }
#endif
