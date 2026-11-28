# GliffMacros

Owns a saved machine's macros: shell scripts Glifftop runs on the host over its shared ssh
connection, before the session, once the screen exists, on demand and at Disconnect.

- `Macro`: a macro's stored fields (`MacroMoment`, `MacroRuns`, `MacroLimits`), with a tolerant
  decoder: a field missing or unreadable takes its moment's default, a script that can't run is
  kept disabled. A name loses control and format characters, its breaks become spaces, and it
  keeps whole characters up to 100 characters and 300 Unicode scalars.
- `MacroText`: the character rules for scripts. Control, format and separator characters are
  refused (but `\n` and `\t`); other characters outside printable ASCII are shown escaped in the
  approval sheet.
- `MacroContext`: a run's `GLIFF_*` variables (moment, reconnect, screen, and the server's
  output once the session exists), each name checked as Get Screens checks one.
  `preview(for:screen:)` is what the editor and the approval sheet show.
- `MacroScript`: the text a run writes on stdin: a first line that defines `glifftop_run` and
  names Glifftop in a comment, `unset` of the wrapper's and the `GLIFF_*` variables, the
  `export` lines (values quoted), the Hyprland lookup, the script, its run, and the line
  `#TOKEN`. The script runs on its own, as the body of `glifftop_run` (which stays defined), so
  its errors give the editor's line numbers. A script that can't run builds nothing.
- `MacroWrapper`: the host side, `sh -c '<wrapper>' glifftop-macro LEN LIMIT TOKEN`. It sends
  its stderr to stdout, runs the text only when all of it arrived, prints a start line and a
  trailer, and ends the run's process group after the trailer, at the limit, or when the
  channel's stdin closes. The Mac keeps stdin open while the script runs, reads to the first
  trailer, then closes the channel.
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
- `MacroToken`: a run's 32 hex digits from `SystemRandomNumberGenerator`; it never prints
  itself.
- **Trust:** only the person's own scripts run, each approved once with its full text in front
  of them. A script travels on the channel's stdin, never on a command line. No script, name,
  output byte, exported value, destination, path, token or key ever reaches `os.Logger`, an
  error's text or a description.
- **Imports:** Foundation, GliffTransport, `os` and `Synchronization` only. Must not import
  GliffSession, GliffMachines, GliffClipboard, GliffVideo, GliffInput, SwiftUI, AppKit, UIKit,
  CryptoKit or Security. It compiles for iOS.
