#if os(macOS)
    import Foundation
    import GliffTestSupport
    import GliffSFTP
    import Testing

    @testable import GliffFiles
    @testable import GliffTransport

    /// Files to and from a real host over the app's own ssh master: a large file both ways,
    /// a tree with a link and a FIFO each way, and a cancelled upload that leaves nothing. Off
    /// unless `GLIFFTOP_LIVE_HOST` names an ssh destination; each test writes only in its own
    /// folder under the host's `$XDG_RUNTIME_DIR`, removed at its end, and is skipped without
    /// one or with less than 512 MiB free there. Only numbers are reported
    /// (`live-files-*.txt`).
    @Suite(
        .enabled(if: LiveFilesHost.target != nil, "set GLIFFTOP_LIVE_HOST to run against a real host"),
        .serialized,
        .timeLimit(.minutes(10)))
    struct LiveFilesTests {
        /// Runs `body` with the host and a local folder, closing both on every path; skipped
        /// (with a note) when the host has no room.
        func withHost(_ body: (LiveFilesHost, TemporaryFolder) async throws -> Void) async throws {
            guard let host = try await LiveFilesHost.open() else {
                Issue.record(
                    "skipped: no $XDG_RUNTIME_DIR, or less than 512 MiB free in it", severity: .warning)
                return
            }
            let local: TemporaryFolder
            do {
                local = try TemporaryFolder()
            } catch {
                await host.close()
                throw error
            }
            do {
                try await body(host, local)
            } catch {
                await host.close()
                local.remove()
                throw error
            }
            await host.close()
            local.remove()
        }

        /// 256 MiB up and back down: the same SHA-256 on this Mac, on the host and back again.
        @Test func a256MiBFileRoundTrips() async throws {
            try await withHost { host, local in
                let source = local.url.appending(path: "glifftop-check-large.bin")
                try writeRandomFile(at: source, mebibytes: 256)
                let sum = try LiveFilesHost.sha256(of: source)

                let up = try await host.transfer(.upload([source], to: host.folder, clash: .keepBoth))
                try #require(up.state == .finished, "the upload ended \(up.state)")
                let remote = try host.path("glifftop-check-large.bin")
                let hostSum = try await host.run(
                    "sha256sum -- \(SSHCommand.shellQuoted(host.directory))/glifftop-check-large.bin")
                #expect(hostSum.hasPrefix(sum))

                let back = local.url.appending(path: "back", directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: back, withIntermediateDirectories: false)
                let down = try await host.transfer(.download([remote], to: back))
                try #require(down.state == .finished, "the download ended \(down.state)")
                #expect(try LiveFilesHost.sha256(of: back.appending(path: "glifftop-check-large.bin")) == sum)

                let bits = Double(256 << 20) * 8 / 1_000_000
                Attachment.record(
                    String(
                        format: "bytes %d\nupload-mbit-per-s %.1f\ndownload-mbit-per-s %.1f\n", 256 << 20,
                        bits / up.seconds, bits / down.seconds),
                    named: "live-files-throughput.txt")
            }
        }

        /// A link and a FIFO inside a folder are skipped and counted, each way; the rest lands.
        @Test func aTreeWithALinkAndAFIFORoundTrips() async throws {
            try await withHost { host, local in
                let tree = local.url.appending(path: "glifftop-check-tree", directoryHint: .isDirectory)
                try local.file("glifftop-check-tree/a.txt", "alpha")
                try local.file("glifftop-check-tree/sub/b.txt", "beta")
                try FileManager.default.createSymbolicLink(
                    atPath: tree.appending(path: "link").path(percentEncoded: false),
                    withDestinationPath: "a.txt")
                try #require(mkfifo(tree.appending(path: "fifo").path(percentEncoded: false), 0o644) == 0)

                let upPlan = try UploadPlan.upload([tree], to: host.folder)
                #expect(upPlan.linksSkipped == 1)
                #expect(upPlan.specialsSkipped == 1)
                let up = try await host.transfer(.upload([tree], to: host.folder, clash: .keepBoth))
                try #require(up.state == .finished, "the upload ended \(up.state)")
                let quoted = SSHCommand.shellQuoted(host.directory + "/glifftop-check-tree")
                let landed = try await host.run("cd \(quoted) && find . | LC_ALL=C sort")
                #expect(landed == ".\n./a.txt\n./sub\n./sub/b.txt\n")

                _ = try await host.run("ln -s a.txt \(quoted)/link && mkfifo \(quoted)/fifo")
                let remote = try host.path("glifftop-check-tree")
                let downPlan = try await DownloadPlan.download(
                    [remote], on: try await host.session(), to: local.url)
                #expect(downPlan.linksSkipped == 1)
                #expect(downPlan.specialsSkipped == 1)
                let back = local.url.appending(path: "back", directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: back, withIntermediateDirectories: false)
                let down = try await host.transfer(.download([remote], to: back))
                try #require(down.state == .finished, "the download ended \(down.state)")
                let copy = back.appending(path: "glifftop-check-tree")
                #expect(try LocalFiles.names(in: copy).sorted() == ["a.txt", "sub"])
                #expect(try String(contentsOf: copy.appending(path: "a.txt"), encoding: .utf8) == "alpha")
                #expect(try String(contentsOf: copy.appending(path: "sub/b.txt"), encoding: .utf8) == "beta")
                Attachment.record(
                    "upload-links-skipped \(upPlan.linksSkipped)\nupload-specials-skipped \(upPlan.specialsSkipped)\n"
                        + "download-links-skipped \(downPlan.linksSkipped)\n"
                        + "download-specials-skipped \(downPlan.specialsSkipped)\n",
                    named: "live-files-tree.txt")
            }
        }

        /// An upload cancelled midway leaves nothing in its folder, no temporary either; the
        /// scratch folder itself is gone once the host is closed.
        @Test func nothingIsLeftInTheRuntimeFolder() async throws {
            var directory: String?
            try await withHost { host, local in
                directory = host.directory
                let source = local.url.appending(path: "glifftop-check-cancel.bin")
                try writeRandomFile(at: source, mebibytes: 256)
                let batch = await host.files.enqueue(
                    .upload([source], to: host.folder, clash: .keepBoth), asker: nil)
                while batch.progress.counts.bytesDone == 0, batch.progress.counts.state.isPending {
                    try await Task.sleep(for: .milliseconds(20))
                }
                await host.files.cancel(batch.id)
                let state = await batch.progress.ended()
                await host.files.dismiss(batch.id)
                #expect(state == .cancelled || state == .finished)
                if state == .cancelled {
                    let left = try await host.run(
                        "ls -A -- \(SSHCommand.shellQuoted(host.directory)) | wc -l")
                    #expect(left.trimmingCharacters(in: .whitespacesAndNewlines) == "0")
                }
                Attachment.record(
                    "cancelled \(state == .cancelled ? 1 : 0)\nbytes-before-cancel \(batch.progress.counts.bytesDone)\n",
                    named: "live-files-cancel.txt")
            }
            guard let directory else { return }
            let checker = try #require(try await LiveFilesHost.open())
            let gone = try await checker.run(
                "[ -e \(SSHCommand.shellQuoted(directory)) ] && echo there || echo gone")
            await checker.close()
            #expect(gone == "gone\n")
        }
    }
#endif
