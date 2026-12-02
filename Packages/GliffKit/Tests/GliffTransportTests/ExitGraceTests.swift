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
            try expectStaysOpen(try pipe("omarchy"))
        }

        /// An end no reader has seen yet waits too.
        @Test func aPipeWithItsEndWaitingStaysOpen() throws {
            try expectStaysOpen(try pipe(ended: true))
        }

        /// Expects `pipe` to stay open at the first check. A failure says what its read end
        /// held: whether it was still open and the same pipe (another test closing or reusing
        /// its descriptor), and what `poll` saw.
        private func expectStaysOpen(_ pipe: Pipe) throws {
            let descriptor = pipe.fileHandleForReading.fileDescriptor
            var before = stat()
            try #require(fstat(descriptor, &before) == 0)
            let closes = ExitGrace.closes(descriptor, readSinceLastCheck: false, check: 1)
            var after = stat()
            let open = fstat(descriptor, &after) == 0
            var entry = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
            let ready = poll(&entry, 1, 0)
            withExtendedLifetime(pipe) {}
            #expect(
                !closes,
                """
                descriptor \(descriptor): open \(open), same pipe \(open && after.st_ino == before.st_ino), \
                poll \(ready), revents \(entry.revents)
                """)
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
            withExtendedLifetime(full) {
                #expect(!ExitGrace.closes(descriptor, readSinceLastCheck: false, check: ExitGrace.checks - 1))
                #expect(ExitGrace.closes(descriptor, readSinceLastCheck: false, check: ExitGrace.checks))
            }
        }

        /// The most seconds from the shell's exit to its output's end at the first check (about
        /// 1 s), on a machine busy with other tests; the last check comes at 10 s, and the
        /// grandchildren below outlast it.
        private static let firstCheckBound: TimeInterval = 6

        /// A loop writing `omarchy` lines for 12 s, the date checked after each thousand.
        private static let writesForTwelveSeconds = """
            end=$(($(date +%s) + 12)); while [ "$(date +%s)" -lt "$end" ]; do \
            i=0; while [ "$i" -lt 1000 ]; do echo omarchy; i=$((i + 1)); done; done
            """

        /// What a shell writes that runs `first`, starts `grandchild` holding its pipes, and
        /// exits (its first 4 KiB at most); and how long after that exit its output ends
        /// (`ShellStamp`).
        private func outputEnd(first: String = "", grandchild: String) async throws -> (
            output: String, afterExit: TimeInterval
        ) {
            let exiting = ShellStamp()
            let connection = try ProcessConnection.launch(
                executable: URL(filePath: "/bin/sh"),
                arguments: ["-c", "\(first)(\(grandchild)) & \(exiting.command); exit 0"],
                classify: SSHErrorClassifier.classify)
            var bytes: [UInt8] = []
            for try await chunk in connection.incoming where bytes.count < 4096 { bytes += chunk }
            return (String(decoding: bytes, as: UTF8.self), try exiting.secondsSince())
        }

        /// A grandchild holding the pipes, quiet: the output still ends about a second after the
        /// process, with what it wrote, not when the grandchild does.
        @Test func aQuietGrandchildLetsTheOutputEnd() async throws {
            let (output, afterExit) = try await outputEnd(first: "echo omarchy; ", grandchild: "sleep 12")
            #expect(output == "omarchy\n")
            #expect(afterExit < Self.firstCheckBound)
        }

        /// A grandchild writing on: the output ends at the first check, not the last. It writes
        /// for 12 s with the shell's own echo, so a slow machine can't make it write less than
        /// once a second; the pipe's close ends it sooner, and nothing ends it later.
        @Test func aWritingGrandchildLetsTheOutputEnd() async throws {
            let (_, afterExit) = try await outputEnd(grandchild: Self.writesForTwelveSeconds)
            #expect(afterExit < Self.firstCheckBound)
        }
    }
#endif
