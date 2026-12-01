#if os(macOS)
    import Foundation
    import GliffSession
    import GliffTestSupport
    import GliffVideo
    import Synchronization
    import Testing

    @testable import GliffMacros
    @testable import GliffTransport

    /// The fake server's path (scripts/test.sh sets it).
    private var fakeServerPath: String? { ProcessInfo.processInfo.environment["GLIFFTOP_FAKE_SERVER"] }

    /// A whole session against `fake-server serve handshake`, its `before` macro run on the local
    /// shell first, as `MacroSession` and `MacroSequence` decide (spec 3.2).
    @Suite(
        .enabled(
            if: fakeServerPath != nil,
            "set GLIFFTOP_FAKE_SERVER (scripts/test.sh does)"),
        .timeLimit(.minutes(1)))
    struct BeforeSessionIntegrationTests {
        /// The fake server, noting whether the marker file existed when it was started, and
        /// keeping its connection to read its verdict.
        final class Server: Transport {
            let marker: URL
            private let inner: ProcessTransport
            private let state = Mutex<(sawMarker: Bool?, connection: ProcessConnection?)>((nil, nil))

            init(marker: URL) {
                self.marker = marker
                inner = ProcessTransport(
                    executable: URL(filePath: fakeServerPath ?? ""), arguments: ["serve", "handshake"])
            }

            func connect() async throws(TransportError) -> any ByteConnection {
                let exists = FileManager.default.fileExists(atPath: marker.path)
                state.withLock { $0.sawMarker = exists }
                let connection = try await inner.connect()
                state.withLock { $0.connection = connection as? ProcessConnection }
                return connection
            }

            var sawMarker: Bool? { state.withLock { $0.sawMarker } }

            /// nil once the fake server exited 0 (the client behaved), else what it said.
            var failure: String? {
                guard let connection = state.withLock({ $0.connection }) else { return "never connected" }
                guard let status = connection.exitStatus else { return "still running" }
                return status == 0
                    ? nil : "exit \(status): " + String(decoding: connection.stderrTail, as: UTF8.self)
            }
        }

        let folder: TemporaryFolder
        let fixture = MacroSessionFixture()
        var marker: URL { folder.url.appending(path: "marker") }

        init() throws { folder = try TemporaryFolder("before-session") }

        var pidFile: URL { folder.url.appending(path: "pid") }

        /// A `before` macro, approved.
        func wake(_ script: String, stops: Bool = false, name: String = "Wake") -> Macro {
            fixture.approved(
                Macro(name: name, moment: .before, script: script, stopsSessionOnFailure: stops))
        }

        /// Runs a session whose `before` macros are `macros`, each batch run through
        /// `MacroSession` and `MacroSequence` on `open`'s connection (the local shell by
        /// default) and cancelled when the session says so, as the app does. It disconnects at
        /// HelloAck, or once the marker exists with `disconnectAtMarker`.
        func session(
            _ macros: [Macro], open: HostConnections.Open? = nil, disconnectAtMarker: Bool = false
        ) async throws -> (SessionEnd?, Server) {
            let local = LocalHostConnection()
            defer { local.killLeftovers() }
            let connections = HostConnections(open: open ?? { _, _ in local })
            let sequence = MacroSequence(
                runner: MacroRunner(connections: connections, target: try SSHTarget("omarchy")))
            let window = Mutex((fixture: fixture, actions: [MacroAction]()))
            let server = Server(marker: marker)
            let transport = BeforeSessionTransport(inner: server) { () throws(TransportError) in
                let first = window.withLock {
                    $0.actions = $0.fixture.connect(.person, macros)
                    return $0.actions
                }
                for batch in first.batches {
                    let running = Task {
                        await sequence.run(batch) { id, run in
                            let cancelled = window.withLock { window in
                                let next = window.fixture.handle(.finished(runID: id, run))
                                window.actions += next
                                return next.cancelled.contains(batch.id)
                            }
                            if cancelled { withUnsafeCurrentTask { $0?.cancel() } }
                        }
                    }
                    await withTaskCancellationHandler {
                        await running.value
                    } onCancel: {
                        running.cancel()
                    }
                }
                let result = window.withLock { $0.actions.lazy.compactMap(\.startResult).first }
                try (result ?? .failure(.cancelled)).get()
            }
            let session = Session(
                transport: transport, configuration: SessionConfiguration(maxWidth: 4096, maxHeight: 4096),
                decoder: NullFrameDecoder())
            let running = Task { await session.run() }
            if disconnectAtMarker {
                _ = await within(.seconds(10)) { FileManager.default.fileExists(atPath: marker.path) }
                await session.disconnect()
            }
            var end: SessionEnd?
            for await status in session.status {
                switch status {
                case .waitingForVideo: await session.disconnect()
                case .ended(let ended): end = ended
                default: break
                }
            }
            await running.value
            await connections.closeAll()
            return (end, server)
        }

        @Test func theMacrosMarkerExistsBeforeTheServerStarts() async throws {
            let (end, server) = try await session([wake("touch '\(marker.path)'\n")])
            #expect(end == .disconnected)
            #expect(server.sawMarker == true)
            #expect(server.failure == nil)
        }

        @Test func aFailingStopMacroEndsWithMacroFailedAndNoServer() async throws {
            let (end, server) = try await session([wake("exit 3\n", stops: true)])
            #expect(end == .connectFailed(.macroFailed))
            #expect(server.sawMarker == nil)
        }

        @Test func aFailingMacroThatDoesntStopLetsTheSessionGoOn() async throws {
            let (end, server) = try await session([wake("exit 3\n")])
            #expect(end == .disconnected)
            #expect(server.sawMarker == false)
            #expect(server.failure == nil)
        }

        @Test func aMacroThatCouldntSignInEndsWithThatFailure() async throws {
            let (end, server) = try await session([wake("true\n")]) { _, _ throws(TransportError) in
                throw .exited(status: 255, failure: .permissionDenied)
            }
            #expect(end == .connectFailed(.permissionDenied))
            #expect(server.sawMarker == nil)
        }

        @Test func aStopEndsTheBatchSoTheNextMacroNeverRuns() async throws {
            let (end, server) = try await session([
                wake("exit 3\n", stops: true), wake("touch '\(marker.path)'\n", name: "Mount"),
            ])
            #expect(end == .connectFailed(.macroFailed))
            #expect(server.sawMarker == nil)
            #expect(!FileManager.default.fileExists(atPath: marker.path))
        }

        @Test func aDisconnectDuringTheMacroEndsItAndNeverStartsTheServer() async throws {
            let script = "sleep 617 & echo $! > '\(pidFile.path)'; touch '\(marker.path)'; wait\n"
            let (end, server) = try await session([wake(script)], disconnectAtMarker: true)
            #expect(end == .disconnected)
            #expect(server.sawMarker == nil)
            let text = try String(contentsOf: pidFile, encoding: .utf8)
            let pid = try #require(Int32(text.trimmingCharacters(in: .whitespacesAndNewlines)))
            #expect(await within(.seconds(5)) { isGone(pid) })
        }
    }
#endif
