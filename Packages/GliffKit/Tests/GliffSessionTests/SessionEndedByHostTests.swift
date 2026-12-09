#if os(macOS)
    import GliffInput
    import GliffProtocol
    import Synchronization
    import Testing

    @testable import GliffSession

    /// gliff 0.5's server sends Error 257 as SIGTERM or SIGINT ends it, then closes: a write can
    /// fail before the reader has read that notice.
    @Suite struct SessionEndedByHostTests {
        /// A streaming session against a scripted server, and a task giving its end.
        private func streaming() async throws -> (ScriptedServer, Session, Task<SessionEnd?, Never>) {
            let server = ScriptedServer()
            let session = Session(
                transport: server, configuration: SessionConfiguration(maxWidth: 5120, maxHeight: 2880),
                decoder: SpyDecoder())
            Task { await session.run() }
            try server.send(fixture: "s00_hello_ack")
            try server.send(fixture: "s01b_stream_config_single")
            for await status in session.status {
                if case .streaming = status { break }
            }
            let ended = Task { () -> SessionEnd? in
                for await status in session.status {
                    if case .ended(let end) = status { return end }
                }
                return nil
            }
            return (server, session, ended)
        }

        /// The notice sent as the pipe broke still says why, whichever end the reader reaches
        /// first (`HandshakeTests` checks the wait itself).
        @Test func aNoticeAsAWriteFailsEndsAsEndedByHost() async throws {
            let (server, session, ended) = try await streaming()
            server.noticeOnFailure.withLock { $0 = "s09c_error_ended_by_host" }
            server.writesFail.withLock { $0 = true }
            session.send(.key(code: 30, pressed: true))
            #expect(await ended.value == .endedByHost)
        }

        /// With no notice, a failed write is a lost connection once the wait is over.
        @Test func aFailedWriteWithNoNoticeIsALostConnection() async throws {
            let (server, session, ended) = try await streaming()
            server.writesFail.withLock { $0 = true }
            session.send(.key(code: 30, pressed: true))
            #expect(await ended.value == .connectionLost)
        }

        /// The person's Disconnect stands, whatever the server says after it.
        @Test func aDisconnectStandsOverALaterNotice() async throws {
            let (server, session, ended) = try await streaming()
            await session.disconnect()
            try server.send(fixture: "s09c_error_ended_by_host")
            #expect(await ended.value == .disconnected)
        }

        @Test func endedByHostIsNeverRetried() {
            #expect(SessionEnd.endedByHost.message == "The host ended the session.")
            #expect(!SessionEnd.endedByHost.mayReconnect)
            #expect(SessionEnd.endedByHost.offersTryAgain)
        }
    }
#endif
