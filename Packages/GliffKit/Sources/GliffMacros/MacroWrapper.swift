internal import GliffTransport

/// The host side of a run: `sh -c '<script>' glifftop-macro <LEN> <LIMIT> <TOKEN>`. The script
/// reads exactly `LEN` bytes of stdin, runs them only when they end with `#TOKEN`, prints the
/// start line, and ends the run's whole process group at its trailer, at the limit, or when
/// the Mac closes the channel.
///
/// - The channel's stdin stays open while the script runs: its end is the cancel. The script
///   itself reads `/dev/null`.
/// - The first trailer, `#TOKEN exit N` or `#TOKEN timeout`, ends the run, and the Mac ends
///   the channel there. Before its `exit` trailer the wrapper ignores TERM and ends the
///   watcher, so the Mac's close no longer ends the group; 1 s after it, so a program the
///   script started detached (`setsid program &`) has left the group, it sends TERM to the rest
///   of the group and KILL 2 s later, which ends the timer too, so the host never waits on the
///   Mac. The wrapper stays
///   for those seconds: on macOS a `kill 0` sent after the group's first process exits can miss
///   members whose parent exited. Anything printed after the first trailer, and the channel's
///   exit status, mean nothing.
public enum MacroWrapper {
    /// The wrapper's own variables, which the prelude unsets before the script runs.
    static let variables = [
        "glifftop_text", "glifftop_token", "glifftop_limit", "glifftop_pid", "glifftop_watch",
        "glifftop_status",
    ]

    /// The status when the host has no `head`.
    static let noHeadStatus: Int32 = 126
    /// The status when the text didn't arrive whole.
    static let notReceivedStatus: Int32 = 125

    /// One line with no single quote, no newline and no backslash before a backslash or a
    /// quote, so csh, tcsh, fish, bash and zsh login shells all pass it to `sh` unchanged.
    /// Each part but the last ends with its own `;` or `&`.
    public static let script = [
        "exec 2>&1;",
        "command -v head >/dev/null || exit \(noHeadStatus);",
        "glifftop_text=$(head -c \"$1\");",
        "case $glifftop_text in *\"#$3\") ;; *) exit \(notReceivedStatus);; esac;",
        "glifftop_token=$3; glifftop_limit=$2; set --;",
        "exec 3<&0 </dev/null;",
        "printf \"#%s start\\n\" \"$glifftop_token\";",
        "(eval \"$glifftop_text\") 3<&- & glifftop_pid=$!;",
        // The group's end: TERM, then KILL. Defined after the script started, which never sees it.
        "glifftop_end() { kill -TERM 0; sleep 2; kill -KILL 0; };",
        // The watcher: the Mac closed the channel.
        "{ trap \"\" HUP TERM; cat <&3 >/dev/null; glifftop_end; } & glifftop_watch=$!;",
        // The timer.
        "{ trap \"\" HUP TERM; sleep \"$glifftop_limit\"; printf \"\\n#%s timeout\\n\" \"$glifftop_token\"; glifftop_end; } 3<&- &",
        // Each `wait` with its stderr thrown away: a shell's notice of a job ended by a signal,
        // which quotes the job's text, goes to it, and never to the output.
        "wait \"$glifftop_pid\" 2>/dev/null; glifftop_status=$?;",
        // The script ended: the Mac's close at the trailer no longer ends the group. A cancel's
        // TERM from the watcher, already sent, can't end the wrapper once the watcher is gone.
        "trap \"\" TERM; kill -KILL \"$glifftop_watch\"; wait \"$glifftop_watch\" 2>/dev/null;",
        "printf \"\\n#%s exit %s\\n\" \"$glifftop_token\" \"$glifftop_status\";",
        // After the trailer, without waiting for the Mac, once a detached program has left.
        "sleep 1; glifftop_end",
    ].joined(separator: " ")

    /// The channel's command: the wrapper and three numbers, never the script.
    public static func commandLine(length: Int, limit: Int, token: MacroToken) -> String {
        "sh -c \(SSHCommand.shellQuoted(script)) glifftop-macro \(length) \(limit) \(token.hex)"
    }
}
