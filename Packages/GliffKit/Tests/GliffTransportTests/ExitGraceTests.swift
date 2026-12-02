#if os(macOS)
    import Foundation
    import Testing

    @testable import GliffTransport

    /// When a process's output pipes close after it exits: once nothing waits in them, so a
    /// reader running late still gets every byte, and a grandchild holding them open doesn't
    /// keep the output from ending.
    @Suite(.timeLimit(.minutes(1))) struct ExitGraceTests {
        /// A pipe holding `bytes`, and its end too when `ended`.
        private func pipe(_ bytes: String = "", ended: Bool = false) throws -> Pipe {
            let pipe = Pipe()
            if !bytes.isEmpty { pipe.fileHandleForWriting.write(Data(bytes.utf8)) }
            if ended { try pipe.fileHandleForWriting.close() }
            return pipe
        }

        /// The reader is late: nothing read since the last check, the bytes still in the pipe.
        @Test func aPipeWithBytesWaitingStaysOpen() throws {
            let full = try pipe("omarchy")
            #expect(
                !ExitGrace.closes(
                    full.fileHandleForReading.fileDescriptor, readSinceLastCheck: false, check: 1))
        }

        /// An end no reader has seen yet waits too.
        @Test func aPipeWithItsEndWaitingStaysOpen() throws {
            let ended = try pipe(ended: true)
            #expect(
                !ExitGrace.closes(
                    ended.fileHandleForReading.fileDescriptor, readSinceLastCheck: false, check: 1))
        }

        /// A grandchild holds it, quiet.
        @Test func aQuietPipeCloses() throws {
            let empty = try pipe()
            #expect(
                ExitGrace.closes(
                    empty.fileHandleForReading.fileDescriptor, readSinceLastCheck: false, check: 1))
        }

        /// A grandchild still writing: the reader keeps up, so what waits is new output.
        @Test func aPipeReadSinceTheLastCheckCloses() throws {
            let full = try pipe("omarchy")
            #expect(
                ExitGrace.closes(full.fileHandleForReading.fileDescriptor, readSinceLastCheck: true, check: 1)
            )
        }

        @Test func theLastCheckClosesAnyway() throws {
            let full = try pipe("omarchy")
            let descriptor = full.fileHandleForReading.fileDescriptor
            #expect(!ExitGrace.closes(descriptor, readSinceLastCheck: false, check: ExitGrace.checks - 1))
            #expect(ExitGrace.closes(descriptor, readSinceLastCheck: false, check: ExitGrace.checks))
        }

        /// What `script` writes, and how long after the shell's exit its output ends. Timed from
        /// the exit, not the launch: a busy machine can take seconds to start the shell.
        private func outputEnd(_ script: String) async throws -> (output: String, afterExit: Duration) {
            let connection = try ProcessConnection.launch(
                executable: URL(filePath: "/bin/sh"), arguments: ["-c", script],
                classify: SSHErrorClassifier.classify)
            let reader = Task {
                var bytes: [UInt8] = []
                for try await chunk in connection.incoming { bytes += chunk }
                return (bytes, ContinuousClock.now)
            }
            #expect(await connection.waitForExit(within: .seconds(30)))
            let exited = ContinuousClock.now
            let (bytes, ended) = try await reader.value
            return (String(decoding: bytes, as: UTF8.self), ended - exited)
        }

        /// A grandchild holding the pipes, quiet: the output still ends about a second after the
        /// process, with what it wrote, not when the grandchild does.
        @Test func aQuietGrandchildLetsTheOutputEnd() async throws {
            let (output, afterExit) = try await outputEnd("echo omarchy; (sleep 10) & exit 0")
            #expect(output == "omarchy\n")
            #expect(afterExit < .seconds(3))
        }

        /// A grandchild writing on: the output ends at the first check, not the last.
        @Test func aWritingGrandchildLetsTheOutputEnd() async throws {
            let (_, afterExit) = try await outputEnd(
                "(i=0; while [ $i -lt 200 ]; do echo omarchy; sleep 0.05; i=$((i+1)); done) & exit 0"
            )
            #expect(afterExit < .seconds(3))
        }
    }
#endif
