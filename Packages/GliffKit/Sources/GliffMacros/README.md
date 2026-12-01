# GliffMacros

Owns a saved machine's macros: shell scripts Glifftop runs on the host over its shared ssh
connection, before the session, once the screen exists, on demand and at Disconnect.

- `Macro`: a macro's stored fields (`MacroMoment`, `MacroRuns`, `MacroLimits`), with a tolerant
  decoder: a field missing or unreadable takes its moment's default, a script that can't run is
  kept disabled. A name loses control and format characters, its breaks become spaces, and it
  keeps whole characters up to 100 characters and 300 Unicode scalars.
- `MacroText`: the character rules for scripts. Control, format and separator characters are
  refused (but `\n` and `\t`); other characters outside printable ASCII are shown escaped in the
  approval sheet. For the editor: `isMarked` (a character it marks), `namesAnotherShell` (a `#!`
  line naming anything but `sh`, env's options and assignments skipped) and
  `normalisingLineEnds` (pasted `\r\n` and `\r`).
- `MacroContext`: a run's `GLIFF_*` variables (moment, reconnect, screen, and the server's
  output once the session exists), each name checked as Get Screens checks one.
  `preview(for:screen:)` is what the editor and the approval sheet show.
- `MacroScript`: the text a run writes on stdin: a first line that defines `glifftop_run` and
  names Glifftop in a comment, `unset` of the wrapper's and the `GLIFF_*` variables, the
  `export` lines (values quoted), the Hyprland lookup, the script, its run, and the line
  `#TOKEN`. The script runs on its own, as the body of `glifftop_run` (which stays defined), so
  its errors give the editor's line numbers. A script that can't run builds nothing.
  `preview(for:context:)` is that text with a sample token, for the editor and the sheet.
- `MacroWrapper`: the host side, `sh -c '<wrapper>' glifftop-macro LEN LIMIT TOKEN`. It sends its
  stderr to stdout, runs the text only when all of it arrived, prints a start line and a trailer,
  and ends the run's process group 1 s after the trailer (a program the script started detached has
  left it by then, and the Mac's close no longer counts), at the limit, or when the channel's stdin
  closes first. The Mac keeps stdin open while the script runs, reads to the first trailer, then
  closes the channel.
- `MacroOutput`: reads a run's bytes: output before the start line (a login banner) is kept,
  the first trailer ends the run, the newline the wrapper adds before it is dropped, a line
  with another token is output. It keeps 64 KiB and counts the rest, and stops at 4 MiB.
- `MacroResult`: how a run ended, in fixed words that carry nothing from the host, its output
  or ssh (`NotStartedKind` says why a run never started); `MacroRun` adds the duration, the
  kept output, the bytes past the cap and, when the channel didn't open, its error.
- `MacroRunner`: one run on a one-shot `ChannelTransport` with `logsStderr: false`
  (`MacroAccess`: `fresh`, `asker`, `opening`): it writes the text once and reads to the first
  trailer, the channel's end, the limit plus 5 s, 4 MiB or a cancel (`.stopped`), then closes
  the channel without waiting for the host's grace.
- `MacroApproval`: Always Run's record, a MAC of a canonical message (a tag, then the machine's
  id, its destination, the moment and the script's bytes, each length-prefixed) by a
  `MacroSealer`, the app's HMAC-SHA256; compared in constant time. A script that can't run is
  never approved, and with no key nothing is (`canRemember` is false).
- `MacroApprovalKeyFile`: the sealer's key, 32 random bytes in a 0600 file in a 0700 folder,
  written under a temporary name with `O_EXCL | O_NOFOLLOW` and linked into place, read with
  `O_NOFOLLOW` and excluded from backups. A link, another's file, a wider mode or another size
  isn't used and isn't replaced. `PrivateFiles` holds those file rules (`create` never takes a
  name already held, `replace` renames over one), and `MacroFileError` says, by kind and with
  no path, why a file can't be used.
- `MacroLog`: a run's entry in its machine's log (`MacroLogEntry`, made from the macro, its context
  and its run): a header `== <ISO date> <moment> "<name>" [reconnect, ]<words>, N.N s, N bytes`,
  then the output (`MacroText.shownOutput`: `\r` dropped, each other line break a new line, tabs
  kept, other hidden characters removed, invalid UTF-8 replaced) indented two spaces, so no output
  line can pass for a header, then a note when it was cut. Never the script or the context. A log
  keeps its last 50 runs, none older than 7 days.
- `MacroLogFile` and `MacroLogStore`: `<machine id>.log` in a 0700 folder (the app's is
  `~/Library/Logs/Glifftop/Macros`), 0600, read with `O_NOFOLLOW` and rewritten whole through
  `PrivateFiles.replace`, at most 50 runs of the largest size; a log left with no run is
  deleted, and one that keeps every run is left alone. `trimAll` also deletes a write's
  leftover temporary file, and one file failing stops no other. Asking whether a log exists
  changes no folder. The store is the one writer: changes run in order on its own serial
  queue, off the shared concurrency pool, each entry dated as it is taken; `url(machineID:)`
  and `flush()` wait for the changes before them, and a failure is logged by kind.
- `MacroToken`: a run's 32 hex digits from `SystemRandomNumberGenerator`; it never prints
  itself.
- `MacroPlan`: which macros a moment runs: the list's enabled ones of that moment whose script
  can run, in list order; a "first connect only" `before` or `ready` one once per connection;
  with automatic runs off, only `manual` ones; of macros sharing an id, the first.
- `MacroSession` (`MacroEvent`, `MacroAction`): one window's rules as a value, fed events with the
  time and the stored list, returning what to do. It asks only at a person's connect (Try Again
  included) and at Run Macro, before the host is reached; elsewhere an unapproved macro is logged
  "Not run: not approved". Answers hold for the connection, for that text and moment. A try, a
  Screen switch (but one after the session ended for good) and a restart in place stay in the
  connection; a switch runs no `disconnect` macros, and a restart no `before` macro again. A switch
  before the session reached HelloAck is that connect again, on the new screen. Disconnect, closing
  and quitting cancel the window's other runs and run the `disconnect` macros only when the session
  reached HelloAck and isn't interrupted, reconnecting or ended, then end the departing session when
  they finish or at 5 s. "Stop the session if this fails" holds only at a person's connect. A
  `before` run that couldn't sign in ends the start with that failure; a shared connection lost as
  its channel opened, a full one or a refused channel doesn't, and the session opens its own, unless
  the macro stops the session if it fails: then the start ends with the channel's failure, which
  offers Try Again. `ready` and `disconnect` runs never open a connection; Run Macro's asks again
  and may open one, with the window's asker. A HelloAck that comes after the window moved on is
  ignored. Run Macro takes any moment's enabled macro not already running (a cancelled run counts
  until it reports) and runs it as `manual`, a `disconnect` one with 30 s; its answer holds for Run
  Macro only. A "first connect only" macro counts once its text was sent (`MacroRun.mayHaveRun`),
  even if stopped.
- `BeforeSessionTransport`: a session's transport with its `before` macros first: `connect()`
  awaits `prepare`, then the inner transport, which is never connected after a cancel or a
  throw; `macroFailed` ends the session `.connectFailed(.macroFailed)`, and a sign-in failure
  thrown passes through as the session's own. `MacroAction.startResult` turns the action that
  ends a `before` batch (`startSession`, `stopSession`, `failStart`) into what `prepare` does.
- `BeforeGate`: one connect's `before` outcome, between the window and its
  `BeforeSessionTransport`: settled once (the first outcome holds), waited for by `prepare`, a
  cancel ending the wait `.cancelled`. It holds values only, never a window.
- `MacroSession.continues`: whether a connect (a try, a Screen switch) keeps the window's rules,
  for the same machine and destination; a person's connect, Try Again and a switch after the
  session ended start the connection again.
- `MacroSequence`: a batch's runs one at a time, in order, saying when each starts; a failure
  doesn't stop the next, and after a cancel the rest are "Stopped" without starting.
  `stop(runID:)` ends one run the same way, or keeps it from starting, and the batch goes on.
- For the window: `MacroSession.canRun` (whether Run Macro would run or ask about a macro now),
  `asksAtRunMacro`, `MacroAction.stopSession`'s `MacroFailure` (the macro and its result),
  `MacroMoment.badgesFailure` (`ready` and `manual`) and `MacroRun.time` ("0.8 s").
- `MacroTemplates`: the built-in starting points (a name, moment, how often, one line of help
  and a script); choosing one copies its text into a new macro.
- **Trust:** only the person's own scripts run, each approved once with its full text in front
  of them. A script travels on the channel's stdin, never on a command line. No script, name,
  output byte, exported value, destination, path, token or key ever reaches `os.Logger`, an
  error's text or a description.
- **Imports:** Foundation, GliffTransport, `os` and `Synchronization` only. Must not import
  GliffSession, GliffMachines, GliffClipboard, GliffVideo, GliffInput, SwiftUI, AppKit, UIKit,
  CryptoKit or Security. It compiles for iOS.
