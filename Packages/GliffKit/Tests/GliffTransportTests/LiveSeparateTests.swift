#if os(macOS)
    import Foundation
    import GliffTestSupport
    import Synchronization
    import Testing

    @testable import GliffPorts
    @testable import GliffTransport

    /// The separate connection for port forwards and files against the system's sshd on
    /// loopback, through the real ssh: opened in batch mode, falling back to the shared one, and
    /// a forward moved between them. Off unless `GLIFFTOP_LIVE_SSHD=1`.
    @Suite(
        .serialized,
        .enabled(
            if: ProcessInfo.processInfo.environment["GLIFFTOP_LIVE_SSHD"] == "1",
            "set GLIFFTOP_LIVE_SSHD=1 to run against a loopback sshd"))
    struct LiveSeparateTests {
        typealias Asker = LiveSignInTests.Asker

        /// Both connections to an sshd as the app makes them: the shared one (socket `m`) asks
        /// through the helper; the separate one (socket `s`) has no asker, so batch mode.
        struct Bench {
            let sshd: LoopbackSSHD
            let asker: Asker
            let target: SSHTarget
            let shared: HostConnections
            let separate: HostConnections
            let route: BulkRoute
            let separateOpens = Counter()

            init(identity: String, asker: Asker) throws {
                sshd = try LoopbackSSHD()
                try sshd.trustHostKey()
                self.asker = asker
                let target = try SSHTarget(LoopbackSSHD.alias)
                let arguments = try ["-F", sshd.config(identity: identity)]
                let (sshd, opens) = (sshd, separateOpens)
                self.target = target
                // The graces never run out: each test closes both at its end.
                shared = HostConnections(
                    open: { _, _ throws(TransportError) in
                        do {
                            return try await LiveSignInTests().open(sshd, identity: identity, asker: asker)
                        } catch let error as TransportError {
                            throw error
                        } catch {
                            throw .launchFailed("\(error)")
                        }
                    }, clock: ManualClock())
                separate = HostConnections(
                    open: { _, _ throws(TransportError) in
                        opens.add()
                        let command = SSHMasterCommand(
                            target: target, socket: sshd.directory.appending(path: "s").path,
                            sshArguments: arguments, marking: .bulk)
                        return try await SystemSSHConnection.open(
                            command: command, executable: URL(filePath: SSHCommand.executable))
                    }, clock: ManualClock())
                route = BulkRoute(shared: shared, separate: separate)
            }

            /// Whether the master on `socket` answers `-O check`.
            func answers(_ socket: String) async throws -> Bool {
                let command = SSHMasterCommand(
                    target: target, socket: sshd.directory.appending(path: socket).path)
                let output = try await ProcessOutput.exit(
                    executable: URL(filePath: SSHCommand.executable), arguments: command.check,
                    timeout: .seconds(5)
                ).get()
                return output.status == 0
            }

            /// Whether an sftp channel through the route answers INIT with VERSION 3.
            func sftpAnswers() async throws -> Bool {
                let transport = BulkTransport(
                    route: route, target: target, request: .subsystem("sftp"), asker: asker)
                return try await LiveSFTPTests.answersVersionThree(transport.connect())
            }

            func close() async {
                await shared.closeAll()
                await separate.closeAll()
                sshd.stop()
            }
        }

        final class Counter: Sendable {
            private let count = Mutex(0)
            func add() { count.withLock { $0 += 1 } }
            var value: Int { count.withLock { $0 } }
        }

        /// A session's lease, the ports' hold on the host, and a forward of the sshd's own port,
        /// active: its entry and its Mac port once it is.
        static func forward(on bench: Bench, _ body: (HostPorts, HostPorts.Entry, Int) async throws -> Void)
            async throws
        {
            let tab = try await bench.shared.lease(for: bench.target, fresh: true, asker: bench.asker)
            defer { await tab.end() }
            let registry = PortsRegistry(route: bench.route, clock: ManualClock())
            let hold = await registry.hold(bench.target, saved: [])
            defer { await hold.end() }
            let ports = try #require(await registry.ports(for: bench.target))
            let destination = ForwardDestination.address(try #require(IPLiteral("127.0.0.1")))
            let id = try #require(
                await ports.forward(remote: bench.sshd.port, destination: destination, localPort: nil))
            var local: Int?
            #expect(
                await eventually(within: .seconds(10)) {
                    if case .active(let port, _) = await ports.entries.first(where: { $0.id == id })?.state {
                        local = port
                    }
                    return local != nil
                })
            try await body(
                ports, try #require(await ports.entries.first { $0.id == id }), try #require(local))
        }

        /// A key that signs in alone opens the separate master in batch mode: the forward and
        /// sftp go on it, with no question and no askpass bridge.
        @Test func aSeparateMasterSignsInByKeyInBatchMode() async throws {
            let bench = try Bench(identity: "id", asker: Asker { _ in .cancel })
            defer { await bench.close() }
            try await Self.forward(on: bench) { _, entry, local async throws in
                #expect(entry.connection == .separate)
                #expect(TCPClient.servesSSH(port: local))
                #expect(try await bench.sftpAnswers())
                #expect(bench.separateOpens.value == 1)
                #expect(try await bench.answers("m"))
                #expect(try await bench.answers("s"))
            }
            let names = try FileManager.default.contentsOfDirectory(atPath: bench.sshd.directory.path)
            #expect(!names.contains("s-a"))
            #expect(bench.asker.questions.isEmpty)
        }

        /// A key with a passphrase: the separate open fails with no question, and the forward
        /// and sftp go on the shared connection, which asked once.
        @Test func aConfigThatAsksFallsBackWithNoQuestion() async throws {
            let bench = try Bench(identity: "id_enc", asker: Asker(LiveSignInTests.passphrase))
            defer { await bench.close() }
            try await Self.forward(on: bench) { _, entry, local async throws in
                #expect(entry.connection == .shared)
                #expect(TCPClient.servesSSH(port: local))
                #expect(try await bench.sftpAnswers())
            }
            #expect(bench.asker.questions.count == 1)
            #expect(bench.separateOpens.value == 1)
            #expect(bench.route.mayOpenSeparate(for: bench.target) == false)
        }

        /// The setting turned off moves a forward to the shared master on its Mac port, while a
        /// TCP connection through the old forward is still open and still carries bytes.
        @Test func aMoveKeepsTheMacPortAndAnOpenConnection() async throws {
            let bench = try Bench(identity: "id", asker: Asker { _ in .cancel })
            defer { await bench.close() }
            try await Self.forward(on: bench) { ports, entry, local in
                #expect(entry.connection == .separate)
                let open = try #require(TCPClient(host: "127.0.0.1", port: local))
                defer { open.close() }
                #expect(String(decoding: open.read(), as: UTF8.self).hasPrefix("SSH-2.0-"))
                bench.route.setUsesSeparate(false)
                #expect(
                    await eventually(within: .seconds(10)) {
                        let moved = await ports.entries.first { $0.id == entry.id }
                        return moved?.connection == .shared
                            && moved?.state == .active(local: local, loopbacks: .both)
                    })
                #expect(TCPClient.servesSSH(port: local))
                open.send("SSH-2.0-glifftop-check\r\n")
                #expect(!open.read().isEmpty)
            }
        }
    }

#endif
