#if os(macOS)
    import Foundation
    import GliffTestSupport
    import GliffFiles
    @testable import GliffSession
    @testable import GliffTransport
    import Testing

    /// What an upload on the session's own ssh connection does to its round trip: one virtual
    /// screen pinged every 250 ms, still, then while 64 MiB files upload over and over into a
    /// folder under the host's `$XDG_RUNTIME_DIR` (removed at the end), at 64 requests in flight
    /// and at 8, as while a session window streams. Recorded, not checked: `live-files-rtt.txt`,
    /// numbers only. Off unless `GLIFFTOP_LIVE_HOST` is set; `GLIFFTOP_LIVE_LINK_SECONDS` makes
    /// each phase that long (15 s by default).
    @Suite(
        .enabled(if: LiveHost.target != nil, "set GLIFFTOP_LIVE_HOST to run against a real server"),
        .serialized,
        .timeLimit(.minutes(10)))
    struct LiveFilesRoundTripTests {
        static let seconds = 15

        @Test func theRoundTripDuringAnUploadIsRecorded() async throws {
            let source = FileManager.default.temporaryDirectory.appending(
                path: "glifftop-check-\(UUID()).bin")
            try writeRandomFile(at: source, mebibytes: 64)
            defer { try? FileManager.default.removeItem(at: source) }
            try await LiveScreens.with(1, terminals: false) { screens in
                let screen = screens[0]
                let target = try SSHTarget(try #require(LiveHost.target))
                guard let (directory, folder) = try await Self.makeFolder(screen.connections, target) else {
                    return
                }
                let ledgerFile = FileManager.default.temporaryDirectory.appending(
                    path: "ledger-\(UUID()).json")
                let registry = FilesRegistry(
                    connections: screen.connections,
                    ledger: TemporaryLedger(store: FileLedgerStore(url: ledgerFile)))
                let files = registry.files(for: target)
                let user = await files.join(asker: nil)
                do {
                    var lines: [String] = []
                    let idle = try await LiveLinkTests.phase("idle", seconds: Self.seconds, screen)
                    lines.append(Self.line(idle, bytes: nil, screen))
                    for (name, streaming) in [("upload-64", false), ("upload-8", true)] {
                        registry.setStreaming(hosts: streaming ? [target.value] : [])
                        let (phase, bytes) = try await LiveLinkTests.phase(
                            name, seconds: Self.seconds, screen
                        ) {
                            try await Self.upload(source, to: folder, files: files, user: user, until: $0)
                        }
                        lines.append(Self.line(phase, bytes: bytes, screen))
                    }
                    Attachment.record(lines.joined(separator: "\n") + "\n", named: "live-files-rtt.txt")
                    #expect(
                        screen.screen.end == nil,
                        "the session ended: \(String(describing: screen.screen.end))")
                } catch {
                    await Self.end(files, user, directory, screen.connections, target, ledgerFile)
                    throw error
                }
                await Self.end(files, user, directory, screen.connections, target, ledgerFile)
            }
        }

        /// A folder made under the host's `$XDG_RUNTIME_DIR`, `then` run in it as `$d`, by path
        /// and as a `RemotePath`; nil, recorded as a skip, without it or with less than 512 MiB
        /// free there, or when `then` fails (a skip of its own).
        static func makeFolder(_ connections: HostConnections, _ target: SSHTarget, then: String = ":")
            async throws -> (String, RemotePath)?
        {
            let directory = try await run(
                """
                [ -n "$XDG_RUNTIME_DIR" ] || exit 0
                free=$(df -Pk "$XDG_RUNTIME_DIR" | awk 'NR == 2 { print $4 }')
                [ "${free:-0}" -ge 524288 ] || exit 0
                d=$(mktemp -d "$XDG_RUNTIME_DIR/glifftop-live-XXXXXX") || exit 0
                { \(then); } || { rm -rf -- "$d"; echo setup-failed; exit 0; }
                echo "$d"
                """, connections, target
            ).trimmingCharacters(in: .whitespacesAndNewlines)
            if directory == "setup-failed" {
                Issue.record("skipped: making the host's test files failed", severity: .warning)
                return nil
            }
            guard directory.contains("/glifftop-live-"),
                let folder = RemotePath(absolute: Array(directory.utf8))
            else {
                Issue.record(
                    "skipped: no $XDG_RUNTIME_DIR, or less than 512 MiB free in it", severity: .warning)
                return nil
            }
            return (directory, folder)
        }

        /// Uploads `source` into `folder` over and over until `end`, removing each copy as it
        /// lands; the bytes sent.
        static func upload(
            _ source: URL, to folder: RemotePath, files: HostFiles, user: FilesUser,
            until end: ContinuousClock.Instant
        ) async throws -> UInt64 {
            try await repeatBatches(files: files, until: end) {
                .upload([source], to: folder, clash: .keepBoth)
            } afterEach: { state in
                if state == .finished, let name = RemoteName(uploading: source.lastPathComponent) {
                    try await files.session(for: user).remove(folder.appending(name).raw)
                }
            }
        }

        /// Runs `job` as a batch over and over until `end`, `afterEach` after each, the last one
        /// cancelled at `end`; the bytes moved.
        static func repeatBatches(
            files: HostFiles, until end: ContinuousClock.Instant, _ job: () -> TransferRequest,
            afterEach: (TransferState) async throws -> Void
        ) async throws -> UInt64 {
            var bytes: UInt64 = 0
            while ContinuousClock.now < end, !Task.isCancelled {
                let batch = await files.enqueue(job(), asker: nil)
                let timer = Task {
                    try await Task.sleep(until: end)
                    await files.cancel(batch.id)
                }
                let state = await withTaskCancellationHandler {
                    await batch.progress.ended()
                } onCancel: {
                    Task { await files.cancel(batch.id) }
                }
                timer.cancel()
                bytes += batch.progress.counts.bytesDone
                await files.dismiss(batch.id)
                try await afterEach(state)
            }
            return bytes
        }

        /// A phase's transfer rate, in Mbit/s to one decimal.
        static func mbitPerSecond(_ bytes: UInt64, _ phase: LiveLinkReport.Phase) -> String {
            String(format: "%.1f", Double(bytes) * 8 / 1_000_000 / ((phase.end - phase.start) / .seconds(1)))
        }

        /// One phase's line: its round trips, and the upload's rate.
        static func line(_ phase: LiveLinkReport.Phase, bytes: UInt64?, _ screen: LiveScreens.Screen)
            -> String
        {
            let trips = LiveLinkReport.roundTrips(screen.screen.written.events)
                .filter { $0.at >= phase.start && $0.at <= phase.end }.map(\.milliseconds)
            let rate = bytes.map { mbitPerSecond($0, phase) } ?? "0"
            return "\(phase.name): rtt-ms \(LiveLinkReport.spread(trips)); upload-mbit-per-s \(rate)"
        }

        static func end(
            _ files: HostFiles, _ user: FilesUser, _ directory: String, _ connections: HostConnections,
            _ target: SSHTarget, _ ledger: URL
        ) async {
            await files.leave(user)
            _ = try? await run("rm -rf -- \(SSHCommand.shellQuoted(directory))", connections, target)
            try? FileManager.default.removeItem(at: ledger)
        }

        /// One `sh` script's output on a channel of the shared connection.
        static func run(_ script: String, _ connections: HostConnections, _ target: SSHTarget) async throws
            -> String
        {
            let lease = try await connections.lease(for: target)
            do {
                let channel = try await lease.channel(command: "sh -c \(SSHCommand.shellQuoted(script))")
                let output = await ProcessOutput.read(channel, maxBytes: 4096, timeout: .seconds(30))
                await lease.end()
                return String(decoding: try output.get(), as: UTF8.self)
            } catch {
                await lease.end()
                throw error
            }
        }
    }
#endif
