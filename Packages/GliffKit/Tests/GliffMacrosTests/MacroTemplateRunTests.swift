import Foundation
import Testing

@testable import GliffMacros

/// The `jq` a template needs, from this Mac's `PATH`; nil leaves the run checks off.
private var jqPath: String? {
    ["/usr/bin/jq", "/opt/homebrew/bin/jq", "/usr/local/bin/jq"].first {
        FileManager.default.isExecutableFile(atPath: $0)
    }
}

/// Omarchy Layout run by `sh` against a stub Hyprland: `hyprctl` keeps windows in a file, and
/// each launcher opens one on the workspace its stub names, as a single-instance program opens
/// its window on whatever workspace has focus. Run from the macro's shell, a launcher opens
/// nothing, as an ssh shell has no display: only Hyprland's `exec_cmd` opens its window.
@Suite(.enabled(if: jqPath != nil, "needs jq"), .timeLimit(.minutes(1)))
struct MacroTemplateRunTests {
    /// The virtual screen's output and workspace, and the real monitor's workspace.
    static let output = "gliff-4242"
    static let workspace = 5
    static let elsewhere = 1

    let folder: TemporaryFolder
    var state: URL { folder.url.appending(path: "windows") }
    var dispatched: URL { folder.url.appending(path: "dispatched") }

    init() throws { folder = try TemporaryFolder("template-run") }

    /// A stub host whose browser opens on `browser`'s workspace and terminals on `terminal`'s.
    func bin(browser: Int, terminal: Int) throws -> URL {
        let bin = folder.url.appending(path: "bin")
        let apps = folder.url.appending(path: "apps")
        for folder in [bin, apps] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        let opens = { (workspace: Int) in
            """
            #!/bin/sh
            n=$(($(wc -l < '\(state.path)') + 1))
            echo "0x$n \(workspace)" >> '\(state.path)'

            """
        }
        let hyprctl = """
            #!/bin/sh
            case "$1 $2" in
            "-j monitors") echo '[{"name":"\(Self.output)","activeWorkspace":{"id":\(Self.workspace)}}]' ;;
            "-j clients")
              printf '['; sep=''
              while read -r a w; do printf '%s{"address":"%s","workspace":{"id":%s}}' "$sep" "$a" "$w"; sep=,; done \\
                < '\(state.path)'
              echo ']' ;;
            dispatch*)
              echo "$2" >> '\(dispatched.path)'
              case "$2" in
              hl.dsp.exec_cmd*)
                p=$(echo "$2" | sed -n 's/^hl.dsp.exec_cmd("\\(.*\\)")$/\\1/p')
                '\(apps.path)'/"$p" ;;
              hl.dsp.window.move*)
                a=$(echo "$2" | sed -n 's/.*address:\\(0x[0-9]*\\).*/\\1/p')
                w=$(echo "$2" | sed -n 's/.*workspace = "\\([0-9]*\\)".*/\\1/p')
                sed -i.old "s/^$a .*/$a $w/" '\(state.path)' ;;
              esac
              echo ok ;;
            *) exit 1 ;;
            esac

            """
        let noDisplay = "#!/bin/sh\necho 'Failed to open display' >&2\nexit 1\n"
        let files = [
            bin.appending(path: "hyprctl"): hyprctl,
            bin.appending(path: "omarchy-launch-browser"): noDisplay,
            bin.appending(path: "omarchy-launch-terminal"): noDisplay,
            apps.appending(path: "omarchy-launch-browser"): opens(browser),
            apps.appending(path: "omarchy-launch-terminal"): opens(terminal),
        ]
        for (url, text) in files {
            try text.write(to: url, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        }
        try "".write(to: state, atomically: true, encoding: .utf8)
        return bin
    }

    /// The template's exit status, run with `GLIFF_OUTPUT` and `GLIFF_HEADLESS=1`.
    func run(on bin: URL) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", MacroTemplates.omarchyLayout.script]
        let jqFolder = URL(filePath: try #require(jqPath)).deletingLastPathComponent().path
        process.environment = [
            "PATH": "\(bin.path):\(jqFolder):/usr/bin:/bin", "GLIFF_OUTPUT": Self.output,
            "GLIFF_HEADLESS": "1",
        ]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }

    /// The workspace of each window, in the order they opened.
    func workspaces() throws -> [Int] {
        try String(contentsOf: state, encoding: .utf8).split(separator: "\n").compactMap {
            $0.split(separator: " ").last.flatMap { Int($0) }
        }
    }

    @Test func itLaysOutThreeWindowsOnItsWorkspace() throws {
        #expect(try run(on: bin(browser: Self.workspace, terminal: Self.workspace)) == 0)
        #expect(try workspaces() == [Self.workspace, Self.workspace, Self.workspace])
    }

    /// Focus went to a real monitor: each terminal opened there, and is moved to the screen's
    /// workspace without following it.
    @Test func aWindowOpenedElsewhereIsMovedToItsWorkspace() throws {
        #expect(try run(on: bin(browser: Self.workspace, terminal: Self.elsewhere)) == 0)
        #expect(try workspaces() == [Self.workspace, Self.workspace, Self.workspace])
        let moves = try String(contentsOf: dispatched, encoding: .utf8).split(separator: "\n").filter {
            $0.hasPrefix("hl.dsp.window.move")
        }
        #expect(
            moves
                == ["0x2", "0x3"].map {
                    #"hl.dsp.window.move({ window = "address:\#($0)", workspace = "\#(Self.workspace)", follow = false })"#
                })
    }

    @Test func aSecondRunDoesNothing() throws {
        let bin = try bin(browser: Self.workspace, terminal: Self.elsewhere)
        #expect(try run(on: bin) == 0)
        let before = try String(contentsOf: dispatched, encoding: .utf8)
        #expect(try run(on: bin) == 0)
        #expect(try workspaces().count == 3)
        #expect(try String(contentsOf: dispatched, encoding: .utf8) == before)
    }
}
