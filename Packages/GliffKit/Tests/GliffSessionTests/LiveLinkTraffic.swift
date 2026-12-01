#if os(macOS)
    import Foundation
    import GliffFiles
    import GliffTestSupport
    import GliffTransport
    import Testing

    /// The traffic `measuresTheSeparateConnection` puts on a forward and on sftp: a zero server on
    /// the host's loopback, a socket through the forward's Mac port, and sftp copies over and
    /// over. Each returns the bytes it moved.
    enum LiveLinkTraffic {
        /// Listens on the host's 127.0.0.1 at the port it is given and prints `ready`; each
        /// connection's first byte picks: `d` sends zeros until it closes, `u` reads and discards.
        static let zeroServer = """
            import socket, sys, threading
            server = socket.socket()
            server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
            server.bind(("127.0.0.1", int(sys.argv[1])))
            server.listen(8)
            print("ready", flush=True)
            zeros = bytes(65536)
            def serve(client):
                try:
                    kind = client.recv(1)
                    if kind == b"d":
                        while True:
                            client.sendall(zeros)
                    elif kind == b"u":
                        while client.recv(65536):
                            pass
                except OSError:
                    pass
                finally:
                    client.close()
            while True:
                client, _ = server.accept()
                threading.Thread(target=serve, args=(client,), daemon=True).start()
            """

        /// The zero server on its channel: closing the channel ends it.
        struct ZeroServer {
            let port: Int
            let channel: any ByteConnection
            let reading: Task<Void, Never>

            func end() async {
                await channel.close()
                await reading.value
            }
        }

        /// Starts the zero server on a channel of `connections`, on a port from 20000 to 29999,
        /// picked again (five tries) when it doesn't print `ready` within 10 s. The channel's end
        /// ends it, and everything under it (`timeout` kept in its group, `--foreground`); it runs
        /// at most 600 s, the run's tag in its arguments for the sweep.
        static func startZeroServer(_ connections: HostConnections, _ target: SSHTarget) async throws
            -> ZeroServer
        {
            let encoded = Data(zeroServer.utf8).base64EncodedString()
            for _ in 0..<5 {
                let port = Int.random(in: 20000...29999)
                let script =
                    "exec 3<&0; { cat <&3 >/dev/null; kill 0; } & exec 0</dev/null 3<&-; "
                    + "echo \(encoded) | base64 -d | timeout --foreground 600 python3 -u - \(port) \(LiveLinkSweep.tag)"
                let channel = try await ChannelTransport(
                    connections: connections, target: target, command: LiveLinkSweep.remote(script)
                ).connect()
                let ready = Flag()
                let reading = Task {
                    var output: [UInt8] = []
                    do {
                        for try await chunk in channel.incoming where !ready.isRaised {
                            output += chunk
                            if String(decoding: output, as: UTF8.self).contains("ready\n") {
                                _ = ready.raise()
                            }
                        }
                    } catch {}
                }
                let server = ZeroServer(port: port, channel: channel, reading: reading)
                if await within(.seconds(10), { ready.isRaised }) { return server }
                await server.end()
            }
            throw TransportError.launchFailed("the zero server never started")
        }

        /// Zeros through the Mac's `port` until `end`: read (`download`) or written, the server
        /// told which by the first byte. Blocking reads and writes, each waiting at most 1 s, on
        /// a thread of its own, off the pool the session's tasks run on.
        static func pump(port: Int, download: Bool, until end: ContinuousClock.Instant) async -> UInt64 {
            await withCheckedContinuation { done in
                Thread { done.resume(returning: blockingPump(port: port, download: download, until: end)) }
                    .start()
            }
        }

        private static func blockingPump(port: Int, download: Bool, until end: ContinuousClock.Instant)
            -> UInt64
        {
            let socket = Darwin.socket(AF_INET, SOCK_STREAM, 0)
            guard socket >= 0 else { return 0 }
            defer { Darwin.close(socket) }
            var timeout = timeval(tv_sec: 1, tv_usec: 0)
            let size = socklen_t(MemoryLayout<timeval>.size)
            setsockopt(socket, SOL_SOCKET, SO_RCVTIMEO, &timeout, size)
            setsockopt(socket, SOL_SOCKET, SO_SNDTIMEO, &timeout, size)
            var on: Int32 = 1
            setsockopt(socket, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
            var address = sockaddr_in()
            address.sin_family = sa_family_t(AF_INET)
            address.sin_port = in_port_t(UInt16(port).bigEndian)
            address.sin_addr.s_addr = inet_addr("127.0.0.1")
            let connected = withUnsafePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    connect(socket, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
            var kind: UInt8 = download ? UInt8(ascii: "d") : UInt8(ascii: "u")
            guard connected == 0, Darwin.send(socket, &kind, 1, 0) == 1 else { return 0 }
            var buffer = [UInt8](repeating: 0, count: 65536)
            var bytes: UInt64 = 0
            while ContinuousClock.now < end {
                let count =
                    download
                    ? recv(socket, &buffer, buffer.count, 0) : Darwin.send(socket, buffer, buffer.count, 0)
                if count > 0 {
                    bytes += UInt64(count)
                } else if count == 0 || (errno != EAGAIN && errno != EWOULDBLOCK) {
                    break
                }
            }
            return bytes
        }

        /// Downloads `file` into a Mac temporary folder over and over until `end`, each copy
        /// removed as it lands; the bytes received. A failed copy throws its error.
        static func download(_ file: RemotePath, files: HostFiles, until end: ContinuousClock.Instant)
            async throws -> UInt64
        {
            let folder = FileManager.default.temporaryDirectory.appending(path: "glifftop-check-\(UUID())")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            return try await LiveFilesRoundTripTests.repeatBatches(files: files, until: end) {
                .download([file], to: folder)
            } afterEach: { state in
                if case .failed(let error) = state { throw error }
                for copy in try FileManager.default.contentsOfDirectory(
                    at: folder, includingPropertiesForKeys: nil)
                {
                    try FileManager.default.removeItem(at: copy)
                }
            }
        }
    }
#endif
