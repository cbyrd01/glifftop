#if os(macOS)
    import Foundation
    import Testing

    /// What `LiveLinkTests` starts on the host (its scrolling terminals, downloads and zero
    /// server) carries this run's tag in its command line; `sweep()` ends whatever is left of it.
    enum LiveLinkSweep {
        static let tag = "glifftop-live-link-" + String(UInt32.random(in: .min ... .max), radix: 16)

        /// `script` for the host's shell, with the tag in its command line: a no-op first, and one
        /// last, so the shell never `exec`s the script's last command in its place.
        static func tagged(_ script: String) -> String { ": " + tag + "; " + script + "\n:" }

        /// `script`, tagged, as an ssh remote command: run by bash whatever the login shell is.
        /// The script has no single quote.
        static func remote(_ script: String) -> String {
            precondition(!script.contains("'"), "a remote script has no single quote")
            return "exec bash -c '" + tagged(script) + "'"
        }

        /// A pattern `pgrep -f` matches to the tag, but not to the command running it.
        static var pattern: String { "'[" + tag.prefix(1) + "]" + tag.dropFirst() + "'" }

        /// Ends each tagged process and everything under it (whose command lines don't carry
        /// the tag), children first.
        static var endTrees: String {
            "end() { for c in $(pgrep -P \"$1\"); do end \"$c\"; done; kill \"$1\" 2>/dev/null; }; "
                + "for p in $(pgrep -f " + pattern + "); do end \"$p\"; done"
        }

        /// Closes, by address, the windows of the tagged processes still running, then ends the
        /// processes and theirs; records an issue when it finds any, as the test should have
        /// ended them itself.
        static func sweep() async {
            do {
                let pids = try taggedProcesses()
                guard !pids.isEmpty else { return }
                let clients = try #require(try LiveHyprland.json("clients") as? [[String: Any]])
                let left = clients.filter { ($0["pid"] as? Int).map(pids.contains) == true }
                let windows = Set(left.compactMap { $0["address"] as? String })
                // Where each window was (monitor id, workspace id), numbers only.
                let places = left.map { client in
                    let workspace = (client["workspace"] as? [String: Any])?["id"] as? Int
                    return "\((client["monitor"] as? Int).map(String.init) ?? "?")/"
                        + (workspace.map(String.init) ?? "?")
                }
                let found =
                    "\(windows.count) windows (monitor/workspace: \(places.joined(separator: ", "))) and "
                    + "\(pids.count) processes the test started were left"
                Issue.record(Comment(rawValue: found))
                try await LiveHyprland.closeWindows(windows)
                _ = try LiveHyprland.run(endTrees)
                try await Task.sleep(for: .milliseconds(500))
                let remaining = try taggedProcesses().count
                #expect(remaining == 0, "\(remaining) processes the test started outlived the sweep")
            } catch {
                Issue.record(error, "sweeping what the test started on the host")
            }
        }

        /// The ids of the host's processes carrying the tag.
        static func taggedProcesses() throws -> Set<Int> {
            Set(try LiveHyprland.run("pgrep -f " + pattern).split(separator: "\n").compactMap { Int($0) })
        }
    }
#endif
