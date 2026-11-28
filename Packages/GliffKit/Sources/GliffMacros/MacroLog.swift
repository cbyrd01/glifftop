public import Foundation

/// One run as the log keeps it: never the script, the host, the destination, the machine's
/// name or the environment. The store dates it when it takes it.
public struct MacroLogEntry: Sendable {
    let moment: MacroMoment
    /// The macro's name, as shown (`Macro.cleanName`).
    let name: String
    let reconnecting: Bool
    let run: MacroRun

    init(moment: MacroMoment, name: String, reconnecting: Bool, run: MacroRun) {
        (self.moment, self.name, self.reconnecting, self.run) = (moment, name, reconnecting, run)
    }

    /// `run` of `macro`, in `context`.
    public init(_ macro: Macro, context: MacroContext, run: MacroRun) {
        self.init(moment: context.moment, name: macro.name, reconnecting: context.reconnecting, run: run)
    }
}

/// The log file's text (spec 6): per run, a header line `== TIME MOMENT "NAME" [reconnect, ]WORDS,
/// N.N s, N bytes`, then the output, each line indented two spaces so none can forge a header,
/// and a line saying where the output was cut, if it was.
enum MacroLog {
    /// One run's lines in the file.
    struct Run {
        let date: Date
        var text: String
    }

    static let keptRuns = 50
    static let keptAge: TimeInterval = 7 * 24 * 60 * 60
    /// The most one run's text can take: its kept output with each byte formatted as long as
    /// it can be (three bytes: U+FFFD for an invalid one, a break's indented new line), and a
    /// header and cut note with the longest name.
    static let largestRunBytes = 3 * MacroOutput.keptLimit + 4096

    private static let header = "== "

    static func format(_ entry: MacroLogEntry, at date: Date) -> String {
        let run = entry.run
        let tenths = Int((run.duration / .milliseconds(100)).rounded())
        var text = "\(header)\(date.formatted(Date.ISO8601FormatStyle())) \(entry.moment.rawValue) "
        text += "\"\(entry.name)\" " + (entry.reconnecting ? "reconnect, " : "") + run.result.words
        text += ", \(tenths / 10).\(tenths % 10) s, \(run.output.count + run.droppedBytes) bytes\n"
        var lines = MacroText.shownOutput(String(decoding: run.output, as: UTF8.self))
            .split(separator: "\n", omittingEmptySubsequences: false)
        if lines.last == "" { lines.removeLast() }
        for line in lines { text += "  \(line)\n" }
        if run.droppedBytes > 0 {
            text += "-- Output cut at \(MacroOutput.keptLimit / 1024) KiB (\(run.droppedBytes) bytes more)\n"
        }
        return text
    }

    /// `text` split into runs, at each header; anything before the first header is dropped. A
    /// header whose time can't be read dates its run to the distant past.
    static func parse(_ text: String) -> [Run] {
        var runs: [Run] = []
        for line in text.split(separator: "\n") {
            if line.hasPrefix(header) {
                runs.append(Run(date: date(of: line), text: ""))
            } else if runs.isEmpty {
                continue
            }
            runs[runs.endIndex - 1].text += "\(line)\n"
        }
        return runs
    }

    /// The runs kept: among the last `keptRuns`, and younger than `keptAge`.
    static func trim(_ runs: [Run], now: Date) -> [Run] {
        let oldest = now.addingTimeInterval(-keptAge)
        return Array(runs.suffix(keptRuns).filter { $0.date > oldest })
    }

    private static func date(of header: Substring) -> Date {
        let time = header.dropFirst(Self.header.count).prefix { $0 != " " }
        return (try? Date.ISO8601FormatStyle().parse(String(time))) ?? .distantPast
    }
}
