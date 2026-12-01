#if os(macOS)
    import Darwin
    import Foundation
    import GliffTestSupport
    import Testing

    @testable import GliffMacros
    @testable import GliffTransport

    /// Macros through the real ssh to the system's sshd on loopback, the wrapper run by the
    /// login shell as on a host. Off unless `GLIFFTOP_LIVE_SSHD=1`.
    @Suite(
        .serialized,
        .enabled(
            if: ProcessInfo.processInfo.environment["GLIFFTOP_LIVE_SSHD"] == "1",
            "set GLIFFTOP_LIVE_SSHD=1 to run against a loopback sshd"),
        .timeLimit(.minutes(2)))
    struct LiveMacroSignInTests {
        /// A master to a loopback sshd and a runner on it; `end()` closes both.
        struct Host {
            let sshd: LoopbackSSHD
            let connection: SystemSSHConnection
            let runner: MacroRunner
            let context: MacroContext

            /// A sign-in that fails stops the sshd it started.
            init() async throws {
                let sshd = try LoopbackSSHD()
                let target = try SSHTarget(LoopbackSSHD.alias)
                let connection: SystemSSHConnection
                do {
                    try sshd.trustHostKey()
                    let command = try SSHMasterCommand(
                        target: target, socket: sshd.directory.appending(path: "m").path,
                        sshArguments: ["-F", sshd.config(identity: "id")])
                    connection = try await SystemSSHConnection.open(
                        command: command, executable: URL(filePath: SSHCommand.executable))
                } catch {
                    sshd.stop()
                    throw error
                }
                (self.sshd, self.connection) = (sshd, connection)
                context = try MacroContext(moment: .manual, reconnecting: false, screen: .virtual)
                runner = MacroRunner(
                    connections: HostConnections(open: { _, _ in connection }), target: target)
            }

            func run(_ script: String, limit: Int = 30) async -> MacroRun {
                await runner.run(macro(script, limit: limit), context: context, access: MacroAccess())
            }

            func macro(_ script: String, limit: Int = 30) -> Macro {
                Macro(name: "Loop", moment: .manual, script: script, timeLimit: limit)
            }

            func end() async {
                await connection.close()
                sshd.stop()
            }

            /// Runs `body` on a new host, and ends the host however `body` ends.
            static func with(_ body: (Host) async throws -> Void) async throws {
                let host = try await Host()
                do {
                    try await body(host)
                } catch {
                    await host.end()
                    throw error
                }
                await host.end()
            }
        }

        let folder: TemporaryFolder
        var pidFile: URL { folder.url.appending(path: "pid") }

        init() throws { folder = try TemporaryFolder("live-macro") }

        /// A script of `MacroLimits.scriptBytes`: comment lines of 64 bytes, then an echo.
        static var wholeScript: String {
            let tail = "echo whole\n"
            let room = MacroLimits.scriptBytes - tail.utf8.count
            let line = "#" + String(repeating: "x", count: 62) + "\n"
            let last = "#" + String(repeating: "x", count: room % 64 - 2) + "\n"
            return String(repeating: line, count: room / 64) + last + tail
        }

        @Test func aWholeScriptArrives() async throws {
            try await Host.with { host in
                let script = Self.wholeScript
                #expect(script.utf8.count == MacroLimits.scriptBytes)
                #expect(host.macro(script).canRun)
                let run = await host.run(script)
                #expect(run.result == .exited(0))
                #expect(String(decoding: run.output, as: UTF8.self) == "whole\n")
            }
        }

        @Test func exitStatusArrives() async throws {
            try await Host.with { host in
                let run = await host.run("echo seven\nexit 7\n")
                #expect(run.result == .exited(7))
                #expect(String(decoding: run.output, as: UTF8.self) == "seven\n")
            }
        }

        @Test func theLimitHoldsOverSSH() async throws {
            try await Host.with { host in
                let run = await host.run("sleep 30\n", limit: 1)
                #expect(run.result == .timedOut(seconds: 1))
                #expect(run.duration < .seconds(6))
            }
        }

        @Test func closingTheChannelEndsTheRemoteSleep() async throws {
            try await Host.with { host in
                let script = "sleep 600 & echo $! > '\(pidFile.path)'\nwait\n"
                let running = Task { await host.run(script) }
                let pid = try #require(await writtenPid(pidFile))
                running.cancel()
                let run = await running.value
                #expect(run.result == .stopped)
                #expect(await within(.seconds(3)) { isGone(pid) })
            }
        }

        /// A script that ignores TERM, and its child, are gone after its limit and after a cancel.
        @Test(arguments: [false, true]) func aTrappedScriptIsGoneAfterBoth(cancel: Bool) async throws {
            try await Host.with { host in
                let script = "trap '' TERM\nsleep 600 & echo $! > '\(pidFile.path)'\nwait\nwait\n"
                let running = Task { await host.run(script, limit: 1) }
                let pid = try #require(await writtenPid(pidFile))
                if cancel { running.cancel() }
                let run = await running.value
                #expect(run.result == (cancel ? .stopped : .timedOut(seconds: 1)))
                #expect(await within(.seconds(5)) { isGone(pid) })
            }
        }

        @Test func killZeroStaysInItsChannel() async throws {
            try await Host.with { host in
                let other = try await host.connection.channel(
                    command: "echo $$; exec sleep 600", logsStderr: false)
                var printed: [UInt8] = []
                for try await chunk in other.incoming {
                    printed += chunk
                    if printed.contains(UInt8(ascii: "\n")) { break }
                }
                let text = String(decoding: printed, as: UTF8.self).trimmingCharacters(
                    in: .whitespacesAndNewlines)
                let pid = try #require(pid_t(text))
                _ = await host.run("kill 0\n")
                try await Task.sleep(for: .milliseconds(500))
                #expect(!isGone(pid))
                kill(pid, SIGKILL)
                await other.close()
            }
        }

        @Test func aSetsidChildSurvives() async throws {
            try await Host.with { host in
                let run = await host.run("\(detachedSleep)\necho $! > '\(pidFile.path)'\n")
                let pid = try #require(await writtenPid(pidFile))
                // Past the wrapper's 1 s grace and the KILL 2 s after it.
                try await Task.sleep(for: .seconds(4))
                #expect(run.result == .exited(0))
                #expect(!isGone(pid))
                kill(pid, SIGKILL)
            }
        }

        @Test func aKilledMasterRunsTheScriptOnce() async throws {
            try await Host.with { host in
                let counter = folder.url.appending(path: "counter")
                let script = "echo run >> '\(counter.path)'\necho $$ > '\(pidFile.path)'\nsleep 600\n"
                let running = Task { await host.run(script) }
                _ = try #require(await writtenPid(pidFile))
                await host.connection.invalidate()
                let run = await running.value
                try await Task.sleep(for: .seconds(1))
                #expect(run.result == .endedWhileRunning)
                #expect(try String(contentsOf: counter, encoding: .utf8) == "run\n")
            }
        }
    }
#endif
