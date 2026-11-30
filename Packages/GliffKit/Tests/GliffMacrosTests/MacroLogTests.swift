import Foundation
import GliffTransport
import Testing

@testable import GliffMacros

/// The log's text: a header per run, the output indented so it can't forge one, nothing
/// hidden, and only recent runs kept.
@Suite struct MacroLogTests {
    private let date = try! Date.ISO8601FormatStyle().parse("2026-11-25T14:03:11Z")

    private func entry(
        _ output: String = "", name: String = "Layout", moment: MacroMoment = .ready,
        reconnecting: Bool = false,
        result: MacroResult = .exited(0), duration: Duration = .milliseconds(1_420), dropped: Int = 0
    ) -> MacroLogEntry {
        MacroLogEntry(
            moment: moment, name: name, reconnecting: reconnecting,
            run: MacroRun(
                result: result, duration: duration, output: Array(output.utf8), droppedBytes: dropped))
    }

    private func format(_ entry: MacroLogEntry) -> String { MacroLog.format(entry, at: date) }

    @Test func formatMatchesTheSpec() {
        #expect(
            format(entry("Opened the browser.\nOpened two terminals.\n"))
                == """
                == 2026-11-25T14:03:11Z ready "Layout" exit 0, 1.4 s, 42 bytes
                  Opened the browser.
                  Opened two terminals.

                """)
        #expect(
            format(
                entry(
                    name: "Wake monitor", moment: .before, reconnecting: true, result: .timedOut(seconds: 10),
                    duration: .seconds(10)))
                == "== 2026-11-25T14:03:11Z before \"Wake monitor\" reconnect, Timed out after 10 s, 10.0 s, 0 bytes\n"
        )
    }

    @Test func aCutOutputSaysSo() {
        let text = format(entry("a\n", dropped: 5000))
        #expect(text.hasSuffix("  a\n-- Output cut at 64 KiB (5000 bytes more)\n"))
        #expect(text.hasPrefix("== 2026-11-25T14:03:11Z ready \"Layout\" exit 0, 1.4 s, 5002 bytes\n"))
    }

    @Test func outputCantForgeAHeader() {
        let forged = "== 2026-11-25T14:03:11Z ready \"Fake\" exit 0, 0.1 s, 0 bytes\n"
        let text = format(entry(forged))
        #expect(text.contains("\n  == 2026"))
        #expect(MacroLog.parse(text).count == 1)
    }

    /// Hidden characters go; every line break, a lone `\r` and U+2028 among them, starts a line.
    @Test func controlCharactersAreRemoved() {
        let text = format(entry("a\u{1B}[31mb\r\n\tc\u{202E}d\u{2028}e\u{0}\n50%\r100%\n"))
        #expect(text.hasSuffix("bytes\n  a[31mb\n  \tcd\n  e\n  50%100%\n"))
    }

    /// The name is the macro's as shown everywhere (`Macro.cleanName`).
    @Test func theNameIsTheMacrosAsShown() throws {
        let macro = Macro(name: "N\u{1B}a\nme", moment: .manual, script: "true\n")
        let context = try MacroContext(
            moment: .manual, reconnecting: false, screen: .focused, output: nil, headless: false)
        let run = MacroRun(result: .exited(0), duration: .zero)
        #expect(format(MacroLogEntry(macro, context: context, run: run)).contains(" \"Na me\" "))
    }

    /// Output as large as it is kept, every byte made as long as formatting can make it, and the
    /// longest name, fit `largestRunBytes`.
    @Test(arguments: [[0xFF], Array("\n".utf8), Array("\u{2028}".utf8)] as [[UInt8]])
    func aRunFitsItsLargestSize(byte: [UInt8]) {
        let output = Array(Array(repeating: byte, count: MacroOutput.keptLimit / byte.count).joined())
        let name = String(repeating: "\u{1F600}", count: MacroLimits.nameLength)
        let entry = MacroLogEntry(
            moment: .disconnect, name: name, reconnecting: true,
            run: MacroRun(
                result: .notReceived, duration: .seconds(299), output: output, droppedBytes: Int.max / 2))
        #expect(format(entry).utf8.count <= MacroLog.largestRunBytes)
    }

    @Test func invalidUTF8IsReplaced() {
        let entry = MacroLogEntry(
            moment: .manual, name: "x", reconnecting: false,
            run: MacroRun(result: .exited(1), duration: .zero, output: [0x61, 0xFF, 0x62]))
        #expect(format(entry).hasSuffix("  a\u{FFFD}b\n"))
    }

    @Test func parseSplitsAtHeaders() {
        let text = format(entry("one\n")) + MacroLog.format(entry("two\n"), at: date.addingTimeInterval(60))
        let runs = MacroLog.parse("stray line\n" + text)
        #expect(runs.map(\.text).joined() == text)
        #expect(runs.map(\.date) == [date, date.addingTimeInterval(60)])
    }

    @Test func trimKeepsTheLast50() {
        let runs = (0..<60).map { MacroLog.Run(date: date.addingTimeInterval(Double($0)), text: "\($0)\n") }
        let kept = MacroLog.trim(runs, now: date.addingTimeInterval(100))
        #expect(kept.map(\.text) == (10..<60).map { "\($0)\n" })
    }

    @Test func trimDropsRunsOlderThan7Days() {
        let day: TimeInterval = 24 * 60 * 60
        let runs = [8, 7.01, 6.99, 1].map {
            MacroLog.Run(date: date.addingTimeInterval(-$0 * day), text: "\($0)")
        }
        #expect(MacroLog.trim(runs, now: date).map(\.text) == ["6.99", "1.0"])
    }

    @Test func noScriptOrHostIsWritten() throws {
        let macro = Macro(name: "Layout", moment: .ready, script: "echo SCRIPT-MARKER\n")
        let context = try MacroContext(
            moment: .ready, reconnecting: false, screen: .named("MONITOR-MARKER"), output: "OUTPUT-MARKER",
            headless: false)
        let run = MacroRun(result: .exited(0), duration: .seconds(1), output: Array("done\n".utf8))
        let text = format(MacroLogEntry(macro, context: context, run: run))
        for marker in ["SCRIPT-MARKER", "MONITOR-MARKER", "OUTPUT-MARKER"] { #expect(!text.contains(marker)) }
        #expect(text.contains("  done\n"))
    }

    @Test(arguments: [(0.0, "0.0 s"), (0.84, "0.8 s"), (0.86, "0.9 s"), (12.0, "12.0 s")])
    func aRunsTimeReadsInTenths(_ seconds: Double, _ shown: String) {
        #expect(MacroRun(result: .exited(0), duration: .seconds(seconds)).time == shown)
    }
}
