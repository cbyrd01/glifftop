#if os(macOS)
    import Foundation
    import GliffTestSupport
    import Testing

    @testable import GliffTransport

    /// What `ProcessConnection` holds for a reader of `incoming` that falls behind: at most
    /// `UnreadBytes.limit`, past which the connection fails instead of filling memory.
    @Suite(.timeLimit(.minutes(1))) struct ProcessUnreadTests {
        private func launch(_ script: String) throws -> ProcessConnection {
            try ProcessConnection.launch(
                executable: URL(filePath: "/bin/sh"), arguments: ["-c", script],
                classify: SSHErrorClassifier.classify)
        }

        /// Output nobody reads, past the limit: the process is ended, and the reader gets what
        /// was held, then the failure. (A bounded producer, so a broken limit can't fill memory.)
        @Test func unreadOutputPastTheLimitEndsTheConnection() async throws {
            let connection = try launch("head -c \(UnreadBytes.limit + (8 << 20)) /dev/zero; exec sleep 30")
            #expect(await connection.waitForExit(within: .seconds(30)))
            var count = 0
            var thrown: (any Error)?
            do {
                for try await chunk in connection.incoming { count += chunk.count }
            } catch {
                thrown = error
            }
            #expect(count <= UnreadBytes.limit)
            #expect(thrown as? TransportError == UnreadBytes.fellBehind)
        }

        /// Output within the limit doesn't wait: the process ends with nobody reading.
        @Test func aSmallOutputEndsUnread() async throws {
            let connection = try launch("echo omarchy")
            #expect(await connection.waitForExit(within: .seconds(30)))
            var bytes: [UInt8] = []
            for try await chunk in connection.incoming { bytes += chunk }
            #expect(String(decoding: bytes, as: UTF8.self) == "omarchy\n")
        }

        /// A reader cancelled between two chunks ends the process too.
        @Test func aReaderCancelledBetweenChunksEndsTheProcess() async throws {
            let connection = try launch("exec cat")
            let pid = connection.processIdentifier
            try await connection.write(Array("omarchy".utf8))
            let reader = Task {
                for try await _ in connection.incoming { try? await Task.sleep(for: .seconds(30)) }
            }
            try await Task.sleep(for: .milliseconds(200))
            reader.cancel()
            #expect(await connection.waitForExit(within: .seconds(10)))
            #expect(kill(pid, 0) == -1)
        }

        /// A reader that keeps only `incoming` still gets every byte and the end.
        @Test func aReaderOfAReleasedConnectionGetsEverything() async throws {
            let size = UnreadBytes.limit / 2
            let incoming = try launch("head -c \(size) /dev/zero").incoming
            let reading = Task {
                var count = 0
                for try await chunk in incoming { count += chunk.count }
                return count
            }
            #expect(try await reading.valueWithin(.seconds(30)) == size)
        }
    }
#endif
