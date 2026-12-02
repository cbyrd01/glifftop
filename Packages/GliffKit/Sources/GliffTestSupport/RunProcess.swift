#if os(macOS)
    public import Foundation

    /// A finished program: its exit status and what it wrote to stdout (and stderr, when merged).
    public struct ProcessResult: Sendable {
        public let status: Int32
        public let output: Data

        /// The output as UTF-8 text.
        public var text: String { String(decoding: output, as: UTF8.self) }
    }

    /// Where a program's stderr goes.
    public enum ProcessStderr: Sendable {
        /// To the test's log, as this process's own stderr.
        case logged
        /// Into the output, with stdout.
        case merged
        /// Nowhere: the null device.
        case discarded
    }

    /// Runs `executable` to its end on a thread of its own (`onThread`), since reading its output
    /// and waiting for its exit block until it is done: on the cooperative pool, a few such waits
    /// at once hold up every other test's tasks. `input` is written to its stdin on another
    /// thread while the output is read, then stdin is closed; a program that exits without
    /// reading it is no error. Without `input` stdin is empty. A nil `environment` keeps this
    /// one.
    public func runProcess(
        _ executable: String, _ arguments: [String], environment: [String: String]? = nil,
        input: Data? = nil, stderr: ProcessStderr = .logged
    ) async throws -> ProcessResult {
        try await onThread {
            Result { () throws -> ProcessResult in
                let process = Process()
                process.executableURL = URL(filePath: executable)
                process.arguments = arguments
                if let environment { process.environment = environment }
                let stdin = input.map { _ in Pipe() }
                let stdout = Pipe()
                process.standardInput = stdin ?? FileHandle.nullDevice
                process.standardOutput = stdout
                switch stderr {
                case .logged: break
                case .merged: process.standardError = stdout
                case .discarded: process.standardError = FileHandle.nullDevice
                }
                try process.run()
                if let input, let writer = stdin?.fileHandleForWriting {
                    // A write to a program gone fails with EPIPE rather than ending this one.
                    _ = fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1)
                    Thread.detachNewThread {
                        try? writer.write(contentsOf: input)
                        try? writer.close()
                    }
                }
                let output = stdout.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                return ProcessResult(status: process.terminationStatus, output: output)
            }
        }.get()
    }
#endif
