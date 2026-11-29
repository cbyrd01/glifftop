#if os(macOS)
    import CryptoKit
    import Foundation
    import Testing

    @testable import GliffFiles
    @testable import GliffTransport

    /// The live check's host (`GLIFFTOP_LIVE_HOST`) for files: the app's own ssh master, the
    /// host's `HostFiles` on it with a user joined, and a scratch folder made by `mktemp -d`
    /// under `$XDG_RUNTIME_DIR` and removed by that exact path.
    final class LiveFilesHost: Sendable {
        static let target = ProcessInfo.processInfo.environment["GLIFFTOP_LIVE_HOST"]
        /// The room the scratch folder needs on the host.
        static let neededKiB = 512 * 1024

        let target: SSHTarget
        let connections: HostConnections
        let files: HostFiles
        let user: FilesUser
        /// The scratch folder on the host, as a path and as a `RemotePath`.
        let directory: String
        let folder: RemotePath

        /// Nil (and nothing left on the host) without `$XDG_RUNTIME_DIR`, or with less than
        /// 512 MiB free there.
        static func open() async throws -> LiveFilesHost? {
            let target = try SSHTarget(try #require(Self.target))
            let connections = HostConnections(open: SystemSSH.opener(), grace: .seconds(1))
            let output: String
            do {
                output = try await run(
                    """
                    [ -n "$XDG_RUNTIME_DIR" ] || exit 0
                    free=$(df -Pk "$XDG_RUNTIME_DIR" | awk 'NR == 2 { print $4 }')
                    [ "${free:-0}" -ge \(neededKiB) ] || exit 0
                    d=$(mktemp -d "$XDG_RUNTIME_DIR/glifftop-live-XXXXXX") || exit 1
                    printf '%s\\n' "$d"
                    """, target, connections)
            } catch {
                await connections.closeAll()
                throw error
            }
            let made = output.split(separator: "\n").last.map(String.init) ?? ""
            guard made.hasPrefix("/"), made.contains("/glifftop-live-"),
                let folder = RemotePath(absolute: Array(made.utf8))
            else {
                await connections.closeAll()
                return nil
            }
            let files = HostFiles(
                host: target.value, channels: FilesChannels(connections: connections, target: target),
                ledger: TemporaryLedger(store: MemoryLedgerStore()), activity: ProcessActivity())
            let user = await files.join(asker: nil)
            return LiveFilesHost(
                target: target, connections: connections, files: files, user: user, directory: made,
                folder: folder)
        }

        private init(
            target: SSHTarget, connections: HostConnections, files: HostFiles, user: FilesUser,
            directory: String, folder: RemotePath
        ) {
            (self.target, self.connections, self.files, self.user) = (target, connections, files, user)
            (self.directory, self.folder) = (directory, folder)
        }

        /// Leaves the files, removes the scratch folder by its path, then ends every connection.
        func close() async {
            await files.leave(user)
            _ = try? await run("rm -rf -- \(SSHCommand.shellQuoted(directory))")
            await connections.closeAll()
        }

        func session() async throws -> SFTPSession { try await files.session(for: user) }

        /// `name` in the scratch folder.
        func path(_ name: String) throws -> RemotePath {
            folder.appending(try #require(RemoteName(uploading: name)))
        }

        /// One `sh` script's output on the host, on a channel of the shared connection.
        func run(_ script: String) async throws -> String { try await Self.run(script, target, connections) }

        private static func run(_ script: String, _ target: SSHTarget, _ connections: HostConnections)
            async throws -> String
        {
            let lease = try await connections.lease(for: target)
            do {
                let channel = try await lease.channel(command: "sh -c \(SSHCommand.shellQuoted(script))")
                let output = await ProcessOutput.read(channel, maxBytes: 65536, timeout: .seconds(30))
                await lease.end()
                return String(decoding: try output.get(), as: UTF8.self)
            } catch {
                await lease.end()
                throw error
            }
        }

        /// Runs `request` through the host's queue, waiting up to `limit` for it to end.
        func transfer(_ request: TransferRequest, within limit: Duration = .seconds(600)) async throws
            -> (state: TransferState, counts: TransferProgress.Counts, seconds: Double)
        {
            let start = ContinuousClock.now
            let batch = await files.enqueue(request, asker: nil)
            let timer = Task {
                try await Task.sleep(for: limit)
                await files.cancel(batch.id)
            }
            let state = await batch.progress.ended()
            timer.cancel()
            await files.dismiss(batch.id)
            return (state, batch.progress.counts, (ContinuousClock.now - start) / .seconds(1))
        }

        /// The file's SHA-256, in hex.
        static func sha256(of url: URL) throws -> String {
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            var hash = SHA256()
            while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty { hash.update(data: chunk) }
            return hash.finalize().map { String(format: "%02x", $0) }.joined()
        }
    }
#endif
