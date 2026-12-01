#if os(macOS)
    import Foundation
    import GliffProtocol
    import GliffSession
    import GliffTestSupport
    import GliffTransport
    import GliffVideo
    import Synchronization
    import Testing

    @testable import GliffMacros

    /// The live host's ssh destination; nil leaves the check off.
    private var liveTarget: String? { ProcessInfo.processInfo.environment["GLIFFTOP_LIVE_HOST"] }

    /// Macros on a real host, on a headless session over the app's own master (spec, "Live
    /// check"). Off unless `GLIFFTOP_LIVE_HOST` names an ssh destination. It opens windows on the
    /// session's virtual screen and closes them by address before the screen ends. Only numbers
    /// are reported, as `live-macros.txt` (`swift test --attachments-path DIR`).
    @Suite(
        .enabled(if: liveTarget != nil, "set GLIFFTOP_LIVE_HOST to run against a real host"),
        .serialized, .timeLimit(.minutes(5)))
    struct LiveMacroTests {
        /// One headless session over the app's connections, and a runner on the same master.
        final class Screen: Sendable {
            let connections = HostConnections(open: SystemSSH.opener())
            let session: Session
            let runner: MacroRunner
            /// The session's HelloAck, and how it ended.
            private let seen = Mutex<(info: SessionInfo?, end: SessionEnd?)>((nil, nil))
            private let running = Mutex<Task<Void, Never>?>(nil)

            init(target: SSHTarget) {
                let command = SSHCommand(
                    target: target, serverArguments: ScreenChoice.virtual.serverArguments)
                session = Session(
                    transport: ChannelTransport(
                        connections: connections, target: target, command: command.remoteCommand),
                    configuration: SessionConfiguration(maxWidth: 1920, maxHeight: 1080),
                    decoder: NullFrameDecoder())
                runner = MacroRunner(connections: connections, target: target)
                let session = session
                running.withLock {
                    $0 = Task { [self] in
                        async let run: Void = session.run()
                        for await status in session.status {
                            switch status {
                            case .waitingForVideo(let reached, _): self.seen.withLock { $0.info = reached }
                            case .ended(let end): self.seen.withLock { $0.end = end }
                            default: break
                            }
                        }
                        await run
                    }
                }
            }

            /// The session's HelloAck, once it came within 60 s; throws once the session ended.
            func reached() async throws -> SessionInfo {
                let seen = await value(within: .seconds(60)) {
                    self.seen.withLock { $0.info != nil || $0.end != nil ? $0 : nil }
                }
                try #require(seen?.end == nil, "the session ended: \(String(describing: seen?.end))")
                return try #require(seen?.info, "no HelloAck within 60 s")
            }

            /// `macro` run at its moment, told the session's screen.
            func run(_ macro: Macro) async throws -> MacroRun {
                let reached = try await reached()
                let context = try MacroContext(
                    moment: macro.moment, reconnecting: false, screen: .virtual, output: reached.output,
                    headless: reached.headless)
                return await runner.run(macro, context: context, access: MacroAccess())
            }

            /// A `manual` macro's output, as text.
            func output(_ script: String, limit: Int = 30) async throws -> (MacroRun, String) {
                let run = try await run(
                    Macro(name: "Check", moment: .manual, script: script, timeLimit: limit))
                return (run, String(decoding: run.output, as: UTF8.self))
            }

            func end() async {
                await session.disconnect()
                await running.withLock({ $0 })?.value
                await connections.closeAll()
            }
        }

        /// The addresses of the windows on the screen's workspace, each `0x` and hex digits.
        static let windows = #"""
            ws=$(hyprctl -j monitors | jq -r --arg o "$GLIFF_OUTPUT" '.[] | select(.name == $o) | .activeWorkspace.id')
            hyprctl -j clients | jq -r --argjson w "$ws" '.[] | select(.workspace.id == $w) | .address'

            """#

        static func milliseconds(_ run: MacroRun) -> Int { Int(run.duration / .milliseconds(1)) }

        @Test func macrosOnAVirtualScreen() async throws {
            let screen = Screen(target: try SSHTarget(try #require(liveTarget)))
            var report: [String] = []
            do {
                _ = try await screen.reached()
                try await ready(screen, &report)
                try await trappedSleep(screen, cancel: false, &report)
                try await trappedSleep(screen, cancel: true, &report)
                try await layout(screen, &report)
            } catch {
                await screen.end()
                throw error
            }
            await screen.end()
            Attachment.record(report.joined(separator: "\n") + "\n", named: "live-macros.txt")
        }

        /// A `ready` macro sees its output among Hyprland's monitors, and Hyprland's instance.
        func ready(_ screen: Screen, _ report: inout [String]) async throws {
            let script = """
                hyprctl -j monitors | jq -e --arg o "$GLIFF_OUTPUT" 'any(.[]; .name == $o)' >/dev/null \\
                  && echo listed=1 || echo listed=0
                [ -n "$HYPRLAND_INSTANCE_SIGNATURE" ] && echo instance=1 || echo instance=0
                echo headless=$GLIFF_HEADLESS

                """
            let run = try await screen.run(Macro(name: "Ready", moment: .ready, script: script))
            #expect(run.result == .exited(0))
            #expect(String(decoding: run.output, as: UTF8.self) == "listed=1\ninstance=1\nheadless=1\n")
            report.append("ready_ms \(Self.milliseconds(run))")
        }

        /// A script that ignores TERM and HUP ends at its 3 s limit, or at a cancel, and no
        /// `sleep 617` is left 3 s later.
        func trappedSleep(_ screen: Screen, cancel: Bool, _ report: inout [String]) async throws {
            let macro = Macro(
                name: "Trapped", moment: .manual, script: "sh -c 'trap \"\" TERM HUP; exec sleep 617'\n",
                timeLimit: 3)
            let started = Task { try await screen.run(macro) }
            if cancel {
                try await Task.sleep(for: .seconds(1))
                started.cancel()
            }
            let run = try await started.value
            #expect(run.result == (cancel ? .stopped : .timedOut(seconds: 3)))
            try await Task.sleep(for: .seconds(3))
            let (_, left) = try await screen.output(
                "pgrep -f '[s]leep 617' >/dev/null && echo found || echo none\n")
            #expect(left == "none\n")
            report.append("\(cancel ? "cancel" : "limit")_ms \(Self.milliseconds(run))")
            report.append("\(cancel ? "cancel" : "limit")_left \(left == "none\n" ? 0 : 1)")
        }

        /// The Omarchy Layout template's own text: three windows on the screen's workspace, and
        /// a second run that does nothing; then every window on it closed by address.
        func layout(_ screen: Screen, _ report: inout [String]) async throws {
            let template = MacroTemplates.omarchyLayout
            let (_, before) = try await screen.output(Self.windows)
            report.append("windows_before \(addresses(before).count)")
            // A new virtual screen's workspace is empty: every window on it after is the run's.
            try #require(addresses(before).isEmpty, "the virtual screen's workspace already has windows")
            var opened: [String] = []
            do {
                let first = try await screen.run(template.macro())
                let (_, after) = try await screen.output(Self.windows)
                opened = addresses(after)
                let second = try await screen.run(template.macro())
                let (_, again) = try await screen.output(Self.windows)
                #expect(first.result == .exited(0))
                #expect(opened.count == 3)
                #expect(second.result == .exited(0))
                #expect(addresses(again) == opened)
                report += [
                    "layout_ms \(Self.milliseconds(first))", "windows \(opened.count)",
                    "layout_again_ms \(Self.milliseconds(second))", "windows_again \(addresses(again).count)",
                ]
            } catch {
                try await close(opened, on: screen)
                throw error
            }
            try await close(opened, on: screen)
            let (_, left) = try await screen.output(Self.windows)
            report.append("windows_left \(addresses(left).count)")
        }

        /// The window addresses in `output`, only those of the form `hyprctl` gives.
        func addresses(_ output: String) -> [String] {
            output.split(separator: "\n").map(String.init).filter { $0.wholeMatch(of: /0x[0-9a-f]+/) != nil }
        }

        /// Closes each window in `addresses` with Hyprland's Lua dispatcher.
        func close(_ addresses: [String], on screen: Screen) async throws {
            guard !addresses.isEmpty else { return }
            let script =
                addresses.map {
                    #"hyprctl dispatch 'hl.dsp.window.close({ window = "address:"# + $0 + #"" })' >/dev/null"#
                }.joined(separator: "\n") + "\nsleep 1\n"
            _ = try await screen.output(script)
        }
    }
#endif
