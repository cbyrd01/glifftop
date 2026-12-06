# Security

## Reporting a vulnerability

Please report it privately, through GitHub's
[private vulnerability reporting](https://github.com/cbyrd01/glifftop/security/advisories/new)
(the repository's **Security** tab ▸ **Report a vulnerability**). Don't open a public issue.

Glifftop is maintained by one person in their own time: expect an answer within a week. Only
the latest commit on `main` is supported.

## What Glifftop trusts

- **ssh.** Glifftop runs the system's `/usr/bin/ssh`, with its own options ahead of anything
  in your ssh config. Opening a connection to a host asks ssh's questions in the window
  through Glifftop's askpass helper: an unknown host key (Allow adds it to `known_hosts`), a
  password, a passphrase or the host's own question. `StrictHostKeyChecking` is `yes` or
  `ask`, never `accept-new` or `no`, so a changed host key is always refused. The helper
  answers only ssh processes Glifftop started, over a socket only you can open, with a
  one-time token. Everything else runs with `BatchMode=yes`. It uses your ssh config, keys
  and agent; it stores no credentials, and never logs or writes what you type.
- **The separate connection** for port forwards and files (Settings ▸ Connection, on by
  default) is a second ssh connection to the same host, through `/usr/bin/ssh` with the same
  config, keys and agent, and trusted as the session's is. It runs with `BatchMode=yes` and no
  askpass helper, so it shows no question; a host that would ask one (a password, a
  passphrase, an unknown key) uses the session's connection instead.
- **Port forwards** listen on this Mac's 127.0.0.1, and ::1 when it has one, nowhere else, on
  ports of 1024 or more. Of your config's forwards only `LocalForward` lines apply, each bound
  to loopback whatever address it names; `RemoteForward` and `DynamicForward` lines don't.
  Before every forward, the config's included, Glifftop checks that no Mac server already
  listens on that port, so a forward never shadows one. Loopback isn't private: any process
  on this Mac, and a web page in its browser, can reach a forwarded port. So a new port on the
  host is offered, not forwarded, unless you turn on **Forward new ports automatically**; even
  then, nothing is forwarded unasked when the host can't name its listeners, and database and
  cache ports are only offered. Every forward shows in the Ports popover, and they end with the
  host's windows. To list its ports, Glifftop runs a fixed shell script on the host that reads
  `/proc/net/tcp` and `ss`; its output is read as untrusted.
- **The remote computer** is trusted with what you send it: your keystrokes while captured,
  and your clipboard while sharing is on. Everything it sends back (video, cursor images,
  clipboard data, the monitor list) is read as untrusted and checked for size and shape.
- **Accessibility** is asked for only when you turn on **Send ⌘Tab and ⌘Space to the host**.
  Glifftop uses it for one event tap that reads key events and takes only ⌘Tab and ⌘Space
  (with ⇧, ⌃ or ⌥), only while a Glifftop window has input captured, re-posting them to
  Glifftop alone, with the modifier changes made while such a chord is held; every other key
  passes untouched, and nothing is recorded or logged but counts. It lets go within 500 ms
  of Glifftop no longer answering, and secure input blinds it. The tap exists only while
  Glifftop takes chords (in front, with input captured): it is made then and removed as soon
  as either ends, so it isn't there to read keys the rest of the time.
- **Revoking Accessibility** from an app while its event tap exists can stop the Mac's
  keyboard input until you log out (a macOS bug, whatever the tap does). Glifftop's tap exists
  only while it is in front and capturing, so turning Glifftop off in System Settings, while
  Glifftop is responding, is safe; revoking it by script (`tccutil`) while it is in front and
  capturing, or while it has stopped responding, is not. Turning the
  setting off, or switching to another app, first avoids it.
- **The clipboard** is shared only after you turn it on and confirm. While Glifftop is in
  front, what you copy on the Mac, passwords included, goes to the remote computer; an item
  marked as a password is flagged so the remote's clipboard history can leave it out. A copy
  made on the remote before you connected is never brought to the Mac.
- **Files** are copied only when you drop, drag or choose them, through the host's own
  `sftp-server` on the separate ssh connection, or the session's. Every reply from it is read
  as untrusted: checked for size and shape, a name holding `/`, `..` or control characters
  refused or shown safely, and the host's error text never shown. Only regular files and folders are
  copied: a link you choose is followed to its file or folder, while links inside a folder,
  FIFOs, sockets and devices are skipped. A copy is written under a temporary name (mode
  0600) and renamed in only when whole, never over an existing item unless you chose
  Replace. Downloads are quarantined, as a browser's are, so Gatekeeper checks them when
  opened, but for an item dragged out to Finder: the system's copy of it, made from the
  app's quarantined download, doesn't carry the mark. Each temporary name is recorded before
  it is made, so one left by a crash or lost link is removed by that exact name later, never
  by a pattern.
- **Logs** go to the system log (subsystem `io.github.cbyrd01.Glifftop`). They never contain
  clipboard contents, clipboard types, file names or paths, nor port numbers, addresses,
  destinations or process names.

## How the app is built

- Not sandboxed: the App Sandbox doesn't allow running `/usr/bin/ssh` with your own ssh
  config and agent. The hardened runtime is on in release builds.
- No third-party Swift packages. Rust appears only in `tools/`, as test tooling, and never
  ships in the app.
- Releases are signed with the maintainer's Developer ID, the app and its askpass helper
  with the hardened runtime and a secure timestamp, notarized by Apple and stapled, as is the
  disk image that holds them. The maintainer builds and signs them on their own Mac
  (`scripts/release.sh`); the signing key never leaves that Mac's keychain. Builds from source
  are signed ad hoc.
