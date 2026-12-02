#if os(macOS)
    import Foundation
    import GliffTestSupport
    import Testing

    /// GliffTestSupport's `runProcess`, which this target's helpers run their shells through.
    @Suite(.timeLimit(.minutes(1))) struct RunProcessTests {
        /// Input past a pipe's buffer, to a program that answers as it reads, still all comes
        /// back: the input is written while the output is read.
        @Test func aLargeInputIsEchoedWhole() async throws {
            // A 251-byte block repeated, so a slip shows; made a byte at a time, 1 MiB takes a
            // debug build a while on the cooperative pool.
            let block = (0..<251).map { UInt8($0) }
            let input = Data((0..<((1 << 20) / block.count)).flatMap { _ in block })
            let run = Task { try await runProcess("/bin/cat", [], input: input) }
            let result = try await run.valueWithin()
            #expect(result.status == 0)
            #expect(result.output == input)
        }

        /// A program that exits without reading its input still gives its status: the unread
        /// input is no SIGPIPE and no error.
        @Test func aProgramThatIgnoresItsInputGivesItsStatus() async throws {
            let input = Data(count: 1 << 20)
            let run = Task { try await runProcess("/bin/sh", ["-c", "exit 3"], input: input) }
            #expect(try await run.valueWithin().status == 3)
        }

        /// Merged, stderr comes in the output with stdout.
        @Test func mergedStderrIsInTheOutput() async throws {
            let run = Task {
                try await runProcess("/bin/sh", ["-c", "echo out; echo err >&2"], stderr: .merged)
            }
            #expect(try await run.valueWithin().text == "out\nerr\n")
        }

        /// Discarded, stderr is /dev/null: the program checks its own.
        @Test func discardedStderrIsTheNullDevice() async throws {
            let isNull = "[ \"$(stat -L -f %d:%i /dev/fd/2)\" = \"$(stat -f %d:%i /dev/null)\" ]"
            let run = Task { try await runProcess("/bin/sh", ["-c", isNull], stderr: .discarded) }
            #expect(try await run.valueWithin().status == 0)
        }
    }
#endif
