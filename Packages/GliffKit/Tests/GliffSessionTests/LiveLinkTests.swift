#if os(macOS)
    import Foundation
    @testable import GliffSession
    import GliffTransport
    import Synchronization
    import Testing

    /// The run's label, and each phase's length when set (a quick run), from the environment:
    /// the measurement is off without a label.
    enum LiveLink {
        static let label = ProcessInfo.processInfo.environment["GLIFFTOP_LIVE_LINK"]
        static let secondsSetting = ProcessInfo.processInfo.environment["GLIFFTOP_LIVE_LINK_SECONDS"]
        static let seconds = secondsSetting.flatMap(Int.init)
    }

    /// What a link does to a session: one virtual screen at 1920×1080, pinged every 250 ms
    /// (never with one unanswered), through seven phases:
    /// - a still screen;
    /// - a terminal scrolling as fast as it can;
    /// - the same with a download from the host on another ssh connection;
    /// - the same with bursts of download on another connection instead;
    /// - the still screen again;
    /// - the scrolling again (how the stream recovers);
    /// - the scrolling with a download on another channel of the session's own connection, as a
    ///   port forward's transfer.
    ///
    /// The link is shaped outside the test (`scripts/shape-link.sh`). Off unless
    /// `GLIFFTOP_LIVE_HOST` and `GLIFFTOP_LIVE_LINK` (the run's label) are set; each phase lasts
    /// `GLIFFTOP_LIVE_LINK_SECONDS` when that is set. Only numbers are reported, as
    /// `live-link-LABEL.txt`. `measuresTheSeparateConnection` compares the separate connection
    /// for forwards and files with the shared one (`LiveLinkTests+Separate`).
    @Suite(
        .enabled(
            if: LiveHost.target != nil && LiveLink.label != nil,
            "set GLIFFTOP_LIVE_HOST and GLIFFTOP_LIVE_LINK to measure a link"),
        .serialized,
        .timeLimit(.minutes(10)))
    struct LiveLinkTests {
        @Test func measuresWhatTheLinkDoes() async throws { try await Self.measuring(Self.measure) }

        /// Runs `measure` with the run's label, checked (and the phases' length when set), then
        /// sweeps what it left on the host, whether it threw or not.
        static func measuring(_ measure: (String) async throws -> Void) async throws {
            let label = try #require(LiveLink.label)
            try #require(label.wholeMatch(of: /[a-z0-9-]+/) != nil, "a label is lowercase letters, digits, -")
            if LiveLink.secondsSetting != nil {
                try #require(
                    (LiveLink.seconds ?? 0) > 0, "GLIFFTOP_LIVE_LINK_SECONDS is a whole number above 0")
            }
            do {
                try await measure(label)
            } catch {
                await LiveLinkSweep.sweep()
                throw error
            }
            await LiveLinkSweep.sweep()
        }

        /// `phase` with `transfer` running beside it until the phase's end, cancelled when the
        /// phase throws; the phase and the bytes the transfer moved.
        static func phase(
            _ name: String, seconds: Int, _ screen: LiveScreens.Screen,
            during transfer: @escaping @Sendable (ContinuousClock.Instant) async throws -> UInt64
        ) async throws -> (LiveLinkReport.Phase, UInt64) {
            let end = ContinuousClock.now + .seconds(LiveLink.seconds ?? seconds)
            let traffic = Task { try await transfer(end) }
            do {
                let phase = try await Self.phase(name, seconds: seconds, screen)
                return (phase, try await traffic.value)
            } catch {
                traffic.cancel()
                _ = try? await traffic.value
                throw error
            }
        }

        /// The seven phases on one virtual screen, reported as `live-link-LABEL.txt`.
        static func measure(_ label: String) async throws {
            try await LiveScreens.with(1, terminals: false, largest: (1920, 1080)) { screens in
                let screen = screens[0]
                var phases: [LiveLinkReport.Phase] = []
                phases.append(try await Self.phase("still", seconds: 30, screen))
                try await Self.openScroller(screen)
                phases.append(try await Self.phase("busy", seconds: 45, screen))
                let download = try Self.startDownload()
                defer { download.terminate() }
                phases.append(try await Self.phase("busy+download", seconds: 45, screen))
                #expect(download.isRunning, "the download ended before its phase did")
                download.terminate()
                let bursts = try Self.startDownload(Self.bursts)
                defer { bursts.terminate() }
                phases.append(try await Self.phase("busy+bursts", seconds: 45, screen))
                #expect(bursts.isRunning, "the bursts ended before their phase did")
                bursts.terminate()
                try await LiveHyprland.closeWindows(screen.screen.opened.withLock { $0 })
                phases.append(try await Self.phase("still-after", seconds: 30, screen))
                try await Self.openScroller(screen)
                phases.append(try await Self.phase("busy-again", seconds: 45, screen))
                let channel = try await Self.startChannelDownload(screen)
                phases.append(try await Self.phase("busy+same-connection", seconds: 45, screen))
                #expect(!channel.ended.isRaised, "the channel's download ended before its phase did")
                channel.reading.cancel()
                await channel.reading.value
                let report = LiveLinkReport.text(
                    phases, events: screen.screen.written.events,
                    interruptions: screen.screen.interruptions.withLock { $0 })
                Attachment.record(report, named: "live-link-\(label).txt")
                #expect(
                    screen.screen.end == nil, "the session ended: \(String(describing: screen.screen.end))")
            }
        }

        /// Pings every 250 ms for `seconds`, never while one is unanswered, so a slow Pong is
        /// measured, not overtaken; the phase's span and the stream at its end.
        static func phase(
            _ name: String, seconds: Int, _ screen: LiveScreens.Screen
        ) async throws -> LiveLinkReport.Phase {
            let session = screen.screen.session
            let start = ContinuousClock.now
            let end = start + .seconds(LiveLink.seconds ?? seconds)
            let written = screen.screen.written
            var lastPing: (at: ContinuousClock.Instant, t: UInt64)?
            while ContinuousClock.now < end {
                let now = ContinuousClock.now
                // A Pong to this Ping or a newer one (which may have taken its place).
                let answered =
                    lastPing.map { ping in (written.newestT(.received, "Pong") ?? 0) >= ping.t } ?? true
                let since = lastPing.map { now - $0.at } ?? .seconds(10)
                if since >= .milliseconds(250), answered, let t = await session.pingNow() {
                    lastPing = (now, t)
                }
                try await Task.sleep(for: .milliseconds(25))
            }
            let info = try await screen.screen.streaming()
            return LiveLinkReport.Phase(
                name: name, start: start, end: ContinuousClock.now,
                stream: "\(info.width)×\(info.height) cap \(info.fpsCap) fps")
        }

        /// A terminal on the screen's workspace listing files without a pause, so most of the
        /// screen changes in every frame; recorded, for the test to close.
        static func openScroller(_ screen: LiveScreens.Screen) async throws {
            try #require(!(try LiveHyprland.run("command -v ghostty")).isEmpty, "the scroller needs ghostty")
            let workspace = try #require(try LiveHyprland.activeWorkspace(on: screen.monitor))
            let before = Set(try LiveHyprland.windows(on: screen.monitor.id))
            let script = LiveLinkSweep.tagged("while :; do ls -l --color=always /usr/bin /usr/lib; done")
            let encoded = Data(script.utf8).base64EncodedString()
            let command = #"ghostty -e bash -c "$(echo "# + encoded + #" | base64 -d)""#
            let lua =
                "hl.dsp.exec_cmd([[" + command + #"]], { workspace = ""# + String(workspace) + #" silent" })"#
            try #require(LiveHyprland.answeredOK(try LiveHyprland.run(LiveHyprland.dispatchCommand(lua))))
            var opened: Set<String> = []
            for _ in 0..<50 where opened.isEmpty {
                try await Task.sleep(for: .milliseconds(100))
                opened = Set(try LiveHyprland.windows(on: screen.monitor.id)).subtracting(before)
            }
            try #require(!opened.isEmpty, "the scroller never appeared on the screen")
            screen.screen.opened.withLock { $0.formUnion(opened) }
            try await Task.sleep(for: .seconds(1))
        }

        /// Zeros from the host on another channel of the session's own ssh connection, as a
        /// port forward's transfer would be, read and thrown away until cancelled.
        /// The reading task, and `ended`, raised once the channel's output ends.
        static func startChannelDownload(
            _ screen: LiveScreens.Screen
        ) async throws -> (reading: Task<Void, Never>, ended: Flag) {
            let target = try SSHTarget(try #require(LiveHost.target))
            let connection = try await ChannelTransport(
                connections: screen.connections, target: target,
                command: LiveLinkSweep.remote("cat /dev/zero")
            ).connect()
            let ended = Flag()
            let reading = Task {
                await withTaskCancellationHandler {
                    do {
                        for try await _ in connection.incoming {}
                    } catch {}
                } onCancel: {
                    Task { await connection.close() }
                }
                _ = ended.raise()
                await connection.close()
            }
            return (reading, ended)
        }

        /// Bursts of zeros of 128 KB to 1 MB, each followed by a pause of 0 to 0.9 s: other
        /// transfers coming and going, so the link's queue varies. A burst that can't be written
        /// (the connection has gone) ends the loop.
        static let bursts =
            "while head -c $(( (RANDOM % 8 + 1) * 131072 )) /dev/zero; do sleep 0.$(( RANDOM % 10 )); done"

        /// `command`'s output from the host for as long as it runs, over the Mac's own ssh to the
        /// same host, thrown away: traffic that shares the link with the session.
        static func startDownload(_ command: String = "cat /dev/zero") throws -> Process {
            let process = Process()
            process.executableURL = URL(filePath: "/usr/bin/ssh")
            process.arguments = [
                "-n", "-T", "-o", "BatchMode=yes", "--", LiveHost.target ?? "", LiveLinkSweep.remote(command),
            ]
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try process.run()
            return process
        }
    }
#endif
