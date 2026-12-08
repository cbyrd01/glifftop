# CLAUDE.md

Guidance for Claude Code (claude.ai/code) in this repository. Machine-specific notes (a test
host, ssh aliases, local paths, work in progress) go in `CLAUDE.local.md`, which is git-ignored
and loaded automatically.

# Glifftop

An unofficial native Mac client for [Gliff](https://github.com/omacom/gliff), the remote
desktop for Hyprland/Omarchy, written in Swift. Not affiliated with Gliff.

## Status

- **Works:**
  - connecting over ssh, with ssh's questions (a new host key, a password, a passphrase) in
    sheets;
  - the picture (H.264 through VideoToolbox, Dual420 recombined in Metal);
  - keyboard and pointer capture, and the remote cursor shape (the Mac pointer shown too,
    under a setting, where the picture draws the host's); the host's Caps Lock and Num Lock
    following the Mac's (gliff-server 0.5+);
  - two input modes: Integrated (⌘ shortcuts over the toolbar are the Mac's) and Capture (the
    pointer kept in the picture);
  - ⌘Q held to quit while a session is live;
  - ⌘Tab and ⌘Space (with ⇧, ⌃, ⌥) sent to the host while captured (under Integrated, over
    the picture), under an optional setting and the Accessibility permission (an event tap);
  - the toolbar's Input menu (also the menu bar's): Send to the Host (Super+Tab,
    Shift+Super+Tab, Super+Space, Print Screen, Insert; released, after an activation's nudge),
    the input mode and Release Input;
  - choosing the screen (a monitor, the focused one, or a virtual screen that follows the
    window);
  - the shared clipboard: text, HTML and images, both ways, off until turned on; copies that
    cross keep the host's (gliff-server 0.5+);
  - saved machines with their options, and reconnecting by itself after a lost link, but not
    after the host ends the session (gliff-server 0.5+);
  - tabs and windows, one session each, sharing one ssh connection per host, with input and
    the host's focus following the window on top;
  - port forwards to this Mac's loopback, on a separate ssh connection per host (Settings ▸
    Connection, on by default), else the session's when the separate one would have to ask:
    the host's new listening ports offered as they appear (or forwarded, under a setting), the
    ssh config's `LocalForward` lines, a machine's saved ports, and ports typed in the Ports
    popover.
  - several monitors at once (Connection ▸ Show All Monitors), the pointer handing over between
    their windows;
  - a saved machine's start macros: shell scripts run on the host over the same connection,
    before the session, once the screen exists, from Connection ▸ Run Macro and at Disconnect,
    each asking first with its whole text shown, and logged on this Mac;
  - files over sftp on the forwards' connection: drops on the picture to the host's
    Downloads, and a Files window per host to browse, upload, download, make and rename
    folders, with the transfers queued, resumable by item, and their temporaries cleaned up by
    a ledger;
  - the Help menu: the guide, its known issues, a new bug or feature issue, and the
    repository, each opened on GitHub;
  - releases: a DMG signed with the maintainer's Developer ID and notarized, drafted on GitHub
    by `scripts/release.sh`, and a Homebrew cask in the maintainer's tap
    (`cbyrd01/homebrew-tap`), moved to each release by `scripts/update-cask.sh`
    (CONTRIBUTING.md, "Releasing").
- **Not yet:**
  - automatic updates.
- **Known, upstream** (described in `docs/known-issues.md`): Hyprland's transparent cursor
  images (0.56.2, 0.57.2) and the host's pointer drawn into a virtual screen; a Hyprland
  config reload freezing a virtual screen under gliff-server 0.4.3 and 0.5.0
  (omacom/gliff#91); black at each virtual screen resize on Omarchy 4.5.0; and, under
  gliff-server 0.4.3, a virtual screen that never resizes on Hyprland 0.57 with a Lua config,
  as Omarchy 4.6.0's (fixed in 0.5.0 by omacom/gliff#110).
- **Docs:** README.md is the overview; `docs/` is the user's guide, one page per topic,
  with `docs/README.md` its contents (Help ▸ Glifftop Help opens it, so keep its name);
  CONTRIBUTING.md has the checks and updating upstream.

## Engineering rules

- **Latest OS and tools only.**
  - The deployment target is macOS 27; GliffKit also declares iOS 27
    (`swift-tools-version: 6.4`).
  - Use the newest Apple APIs freely, with no `#available` guards and no fallbacks for older
    systems.
  - The targets rise with each new major OS.
- Never put Liquid Glass on the video view; use it only on chrome and overlays.
- **A general-purpose client:** Glifftop connects to any compatible Gliff server. Never
  hardcode a host in code, UI text, defaults or designs; UI text names the host the person
  typed. Examples use `omarchy`.
- Swift 6 language mode, strict concurrency, no warnings.
- SwiftUI app lifecycle with Observation; AppKit only where SwiftUI can't do the job (the
  video and input view, the pasteboard, the cursor, the system shortcuts' event tap).
- Small modules in the local package `Packages/GliffKit`, with dependencies pointing one way.
  - Everything below the UI imports only Foundation, VideoToolbox, CoreMedia, Metal,
    CoreVideo, `os` and `Synchronization`.
  - GliffKit compiles for iOS (`scripts/ios-check.sh`).
- **No third-party Swift packages.** Rust is allowed only in `tools/`, as test tooling.
- Swift Testing (`import Testing`), with TDD: watch each test fail before writing the code
  that passes it.
- Log through `os.Logger` with subsystem `io.github.cbyrd01.Glifftop`. No `print`.
- **Never log clipboard contents, remote mime types, file names or paths.** Log counts only.
- Small, single-purpose files of at most 400 lines. Each module has a `README.md` saying what
  it owns and what it must not import.
- Comments and docs state the current rule or fact. History belongs in git.
- `scripts/test.sh` is the gate before every commit.

## Workflow

- Each piece of work is built on its own branch and lands on `main` through a pull request.
  `main` is protected: pull requests only, no force push or deletion.
- Per task: the gate, then `/simplify`, then the gate, then `/code-review high` (fix each
  finding test-first), then the gate, then commit.
- The git `pre-commit` hook blocks Claude's commits that change code, or the files through
  which third-party code enters, unless `/simplify` and `/code-review` both ran since the last
  commit.
- A milestone ends with `/code-review xhigh`, `/security-review` and
  `scripts/check-upstream.sh`.

## Apple skills

Apple's Xcode agent skills (`swiftui-specialist`, `swiftui-whats-new-27`, `modernize-tests`,
`xctrace`) are used from `.claude/skills/`. Apple's licence doesn't allow redistributing them,
so they are not in the repo: `scripts/check-apple-skills.sh --install` exports them from your
own Xcode, if they match the reviewed checksums in `scripts/apple-skills.sha256`. After an
Xcode update, run `scripts/check-apple-skills.sh`; it keeps a changed export in
`.build/apple-skills-export` for review.

This file wins over any skill, including a skill's "supersedes prior training" claims:

- `swiftui-specialist`: its examples use `print`; we use `os.Logger`. GliffKit never imports
  SwiftUI.
- `swiftui-whats-new-27`: never add `#available` gating. Check each API's macOS column: toolbar
  overflow, pinned trailing and status-bar placements are iOS-only.
- `modernize-tests`: Swift Testing only, no XCTest, not even for UI or `measure` tests.
- `audit-xcode-security-settings` is not adopted; any setting from it goes into
  `Config/*.xcconfig`, never the project file.

## Setup

- Building the app needs only Xcode 27.2 and its Metal Toolchain (`xcodebuild
  -downloadComponent MetalToolchain`, or Xcode ▸ Settings ▸ Components).
- **The gate needs more, once per clone:** `mise install` (gitleaks, Rust 1.100, sfw; pinned
  in `mise.toml`, checksums in `mise.lock`), then `scripts/cargo-net.sh fetch --locked`. The
  gate's scripts need mise's tools on `PATH` (`mise activate`, or
  `MISE_EXEC_AUTO_INSTALL=false mise exec --` as `make` does).
- **Committing and Claude Code need, once per clone:** `scripts/install-hooks.sh` (sets
  `core.hooksPath` to `scripts/git-hooks`) and `scripts/check-apple-skills.sh --install`.
- **Crate downloads go through Socket Firewall Free (`sfw`), never plain cargo.**
  - `.cargo/config.toml` sets `net.offline = true`. A "--offline was specified" error means
    run `scripts/cargo-net.sh fetch --locked`.
  - `scripts/cargo-net.sh <cargo args>` is the only online path. Don't pass
    `net.offline=false` or `CARGO_NET_OFFLINE` any other way.
  - Cargo's `min-publish-age` cooldown is 7 days. Cargo dependencies always use `--locked`.
  - sfw only sees downloads: a crate already in `~/.cargo/registry`, or a git dependency, isn't
    checked.
  - sfw is third-party (PolyForm Shield licence), and its telemetry can't be turned off:
    machine id, package names and versions, and the GitHub org from git remotes.

## Commands

- **Makefile:** short names for the commands below; `make` alone lists them. `make build`
  (the app, into `.build/xcode`), `make run`, `make test` (the full gate), `make kit`
  (GliffKit's tests; `FILTER=CBORTests` for one suite), `make ios`, `make release` (a
  notarized DMG to try; `TAG=v…` drafts the GitHub release), `make cask TAG=v…` (the tap's
  pull request, after publishing), `make setup` (the once-per-clone
  steps) and `make clean`.
- **Full gate:** `scripts/test.sh`. It prints one line per step, and on failure only that
  step's output. It runs, in order:
  - gitleaks;
  - `swift format lint --strict` (GliffKit, the app and `tools/encode-fixtures`);
  - `scripts/check-sources.sh` (no `print`/`debugPrint`/`dump`/`NSLog` outside tests, files of
    at most 400 lines, a `// reason` line above each `swift-format-ignore`, one log subsystem,
    no `waitUntilExit` in a test outside `Live*.swift`: GliffTestSupport's `runProcess` instead);
  - `scripts/check-xcodeproj.sh` (no setting both in the project and in `Config/`);
  - the scripts' own tests, `scripts/tests/*-test.sh` (stub tools, no network);
  - `cargo build` and `cargo test` of `tools/fake-server` (`--locked`);
  - the fixture drift check: the golden fixtures and synthetic planes, regenerated from the
    pinned upstream Rust, must match the committed bytes;
  - `swift test` of `tools/encode-fixtures` (it never runs the tool);
  - `swift test`, with `GLIFFTOP_FAKE_SERVER` pointing at the built fake server, ended after
    10 minutes (`scripts/time-limit.sh`), naming the tests that never finished;
  - `scripts/app-build.sh`, an `xcodebuild` of the app into `.build/xcode`;
  - `scripts/ios-check.sh`.
- **GliffKit tests:** `cd Packages/GliffKit && swift test`. For one suite, add
  `--filter CBORTests` (or another suite name).
- **Secret scanning:** gitleaks is pinned in `mise.toml`, and the pre-commit hook runs
  `gitleaks git --pre-commit --staged`.
  - Record a false positive in `.gitleaksignore`, by fingerprint.
  - Don't loosen `.gitleaks.toml`, and don't use `--no-verify`.
- **Claude Code hooks** (`.claude/hooks/`, wired up in `.claude/settings.json`) act on the
  session's working directory, so they follow a git worktree.
  - `format-lint.sh` runs after every Edit/Write of a `.swift` file: `swift format` in place,
    then `swift format lint --strict` and `scripts/check-sources.sh`. Exit 2 means fix the
    reported violations.
  - `stop-gate.sh` runs when Claude stops:
    - if GliffKit's Swift changed since `HEAD`, GliffKit must build, tests included;
    - if `Glifftop/` or `Config/` changed, the app must build.
    - It skips the build when the tree is unchanged since its last clean pass.
  - `record-review.sh` notes each `/simplify` and `/code-review`, with the `HEAD` it ran at, in
    `claude-reviews` in the worktree's own git dir (`.git/claude-reviews` in the main checkout),
    for the pre-commit hook; each worktree keeps its own record.
  - **Guardrails:** `.claude/settings.json` denies edits to:
    - `.swift-format`, `.gitleaks.toml`, `.claude/settings.json`, `.claude/hooks/`,
      `scripts/git-hooks/`;
    - `Glifftop.xcodeproj/`, `.cargo/`, `scripts/cargo-net.sh` and the capture checks;
    - `--no-verify`, `CLAUDECODE`, `core.hooksPath`, and cargo-offline and crate-cooldown
      overrides.

    These are guardrails against slips, not a security boundary. Only the maintainer changes
    those files.
- **The app project:** `Glifftop.xcodeproj` is a plain Xcode project, and it is committed.
  - App sources live in `Glifftop/`, a synchronized folder: add files there with no project
    edit.
  - Build settings live in `Config/*.xcconfig`.
  - The project file is `Glifftop.xcodeproj/project.xcproj`, Xcode 27's JSON5 text format.
    Read it freely (`plutil -convert json -o - …`), but never edit it; structural changes are
    made in Xcode by the maintainer.
- **Golden fixtures** come from upstream's Rust and are committed.
  - Regenerate them with
    `cargo run --quiet --locked --manifest-path tools/fake-server/Cargo.toml -- fixtures Packages/GliffKit/Tests/GliffProtocolTests/Fixtures`.
  - Never hand-edit `.cbor` fixtures, plane files or `.h264` streams. A drift failure means the
    Swift side, or the pinned rev, is wrong.
  - `glifftop-fake-server planes <dir>` writes the synthetic video pictures (Dual420 planes and
    the BGRA a client must show) with upstream's own colour and chroma code.
  - `tools/encode-fixtures` (Swift, Apple frameworks only) encodes the planes into the H.264
    test streams in `…/Fixtures/synthetic/streams`. VideoToolbox's bytes can change between
    OS releases, so the gate doesn't run it: regenerate by hand (its README) and review the
    diff.
- **The fake server:** `glifftop-fake-server serve <scenario> [flags]` is a scripted
  gliff-server on stdin/stdout (`serve` with no scenario prints the list). It exits 0 when the
  client behaved, 1 with one `fake-server: ` line on stderr when it didn't, and 2 on bad usage.
  - `serve stream --streams DIR [--size WxH]` replays `NNN.main.h264` (and `NNN.aux.h264`
    under Dual420) from `DIR`, one file per frame, the first a keyframe.
  - `serve input [--keymap-first] [--expect-keys N] [--expect-pointer N] [--expect-nudge]
    [--expect-locks N] [--pong-delay MS] [--coalesce-pongs MS]` streams two frames, then checks
    the client's input until Bye or EOF:
    - no key or button pressed twice, released unheld, or still held at the end;
    - motion inside the streamed 1280×720 output;
    - a scroll's value finite, and its stop after a scroll of that axis;
    - no empty keymap;
    - no `Locks` unless `--feature lock-state` is given.

    The flags require the Keymap first, at least N keys, and at least N pointer messages;
    `--expect-nudge` requires a window activation's nudge before any other input: two motions
    1 apart on x, at the same y. `--expect-locks` requires at least N `Locks` before the first
    motion, key, button or scroll. `--pong-delay` answers each Ping MS late, reading nothing
    meanwhile. `--coalesce-pongs` queues each Pong MS, still reading, and drops one still
    queued when a newer one is, as upstream's writer does. The two don't go together.
  - `serve cursor [--valid-only]` sends three cursor shapes after the StreamConfig, then two
    frames:
    - a valid 2×2 shape (id 7), its frame four bytes longer than it declares;
    - one with its hotspot outside (id 8);
    - one whose pixels are a byte short (id 9).

    `--valid-only` sends only the first.
  - `serve resize [--headless] [--expect-resizes N]` streams two frames.
    - It then answers each Resize much as upstream does, with a StreamConfig and a keyframe: a
      mirror of its 1280×720 output fitted, never larger; a virtual screen rounded by
      `clean_mode`.
    - It fails on a Resize under 320×240, a scale outside 0.5–4, the same request twice, or
      fewer than N.
  - `serve clipboard-offer [--hostile] [--expect-seen]` streams two frames, offers text, HTML
    and a PNG (serial 1), and serves each request until Bye or EOF.
    - It fails on an even or reused id, another serial, a file request, client `Data`, an abort
      of an id never requested, or a client offer with files.
    - `--hostile` sends a stray chunk first and each HTML as one chunk over 256 KiB, and fails
      unless the client aborts each.
    - `--expect-seen` fails unless each client offer has `seen_server` (or none before any
      has), never past 1 or going back, and one has 1.
  - `serve clipboard-request` streams two frames, then needs the client's text offer and reads
    it at once.
    - The text must come in order, as the test pattern (byte i is i % 251), over more than four
      chunks and never past the window.
    - With four chunks unacked it asks for a type not offered, which must be refused before a
      fifth chunk.
    - A stale serial and an odd id must be refused.
    - Then it offers its own clipboard and waits for Bye.
- **Live check** (needs a real host; a headless session): run
  `GLIFFTOP_LIVE_HOST=<ssh host> GLIFFTOP_LIVE_SECONDS=60 swift test --no-parallel --filter
  'LiveSessionTests|LiveResolutionTests|LiveScreenListTests|LiveClipboardTests|LiveHostConnectionTests|LiveFocusTests|LiveCaptureTests|LivePortsTests|LiveMonitorsTests|LiveFilesTests|LiveFilesRoundTripTests|LiveMacroTests'
  --attachments-path DIR` in `Packages/GliffKit`.
  - It streams the screen, resizes a virtual screen (which the server removes at the end),
    asks for one at Standard (and at Automatic with `--video cpu`) and lists the monitors.
  - It opens the app's own ControlMaster: two channels on one master, and a channel without its
    master failing at once, with no second sign-in.
  - It offers two test strings as the Mac's clipboard, an ordinary one and one marked as a
    password. Each becomes the host's clipboard; the ordinary one stays in its clipboard
    history, and the password must not.
  - It opens two virtual screens on one master, with a terminal on each (closed by address at
    the end): activation moves the host's focus to the screen in front, the host's pointer
    matches `hyprctl cursorpos` (also on a virtual screen at 2×), and Super held on one screen
    types no digit on the other.
  - It switches between two screens by a tab chord's keys, typing a letter at once after each
    switch into a terminal that shows its keys in its title, paced and then in one burst after
    an idle gap: every key lands, in order, on the screen in front.
  - Capture's checks: the server's rounding and clamp of a motion match `VirtualPointer`'s, a
    workspace change's warp is followed, a ⌘-scroll holds Super, and 50 Super taps on one
    screen, each followed at once by a digit on the other, never change the other's
    workspace. Whether a key hides the host's pointer is recorded, not checked. They need the
    host's Super+digit to keep to the monitor in front, as omarchy's do, and stop otherwise.
  - It runs a web server on the host's 127.0.0.1 for at most 60 s, serving a directory it makes
    under `$XDG_RUNTIME_DIR` and removes at the end (skipped without either or `python3`): the
    port watcher sees it within 4 s, a forward serves its page, a forward comes back on the same
    Mac port after the connection dies, and no watcher shell is left once the graces end.
  - Several monitors: the listed positions match `hyprctl`; every monitor mirrored at once,
    each at its size, two mirrors' activation nudges landing on their monitors, and the host's
    pointer on a mirror at half its monitor's size matching `hyprctl cursorpos` (each under a
    minute, motion only, the pointer and focus put back); the clipboard handed over between
    two virtual screens; and a mirror of a virtual screen's output ending with it.
  - Files, in a folder it makes under `$XDG_RUNTIME_DIR` and removes (skipped without it or
    with less than 512 MiB free there): 256 MiB up and down with the same SHA-256 on each side;
    a tree's link and FIFO skipped and counted each way; a cancelled upload leaving nothing.
    A virtual screen's round trip is recorded still and while files upload on its connection,
    at 64 requests in flight and at 8.
  - Macros on a headless session over the app's own master: a `ready` macro finds its output
    among Hyprland's monitors, and its Hyprland instance; a script that ignores TERM and HUP
    ends at its limit or a cancel, leaving no child; the Omarchy Layout template opens its
    three windows and does nothing the second time.
  - It writes numbers-only `live-*.txt` files. It is off in the gate.
- **Link measurement** (a real host, as the live check): run `GLIFFTOP_LIVE_HOST=<ssh host>
  GLIFFTOP_LIVE_LINK=<label> swift test --no-parallel --filter LiveLinkTests
  --attachments-path DIR` in `Packages/GliffKit`; it takes about 10 minutes. The host needs
  Ghostty and bash, as the focus checks do, and python3 for the second test (skipped without).
  - One virtual screen at 1920×1080, pinged every 250 ms, through seven phases: still; a
    terminal scrolling as fast as it can; that with a download on another ssh connection, then
    with bursts of download; still again; scrolling again; and scrolling with a download on
    another channel of the session's own connection, as a port forward's transfer.
  - It writes `live-link-<label>.txt`: per phase, frames, Mbit/s, stream changes,
    interruptions, frame sizes, ping and ack times, and a row per second.
  - A second test, `measuresTheSeparateConnection`, compares the two connections on the same
    screen, a terminal scrolling throughout: scrolling alone, then a download and an upload
    through a port forward and through sftp, each on the session's connection, then the
    separate one (checked to be that connection; the forward keeps its Mac port). It writes
    `live-link-<label>-separate.txt`, the same report followed by each phase's transfer rate.
    `--filter LiveLinkTests/measuresTheSeparateConnection` runs it alone.
  - `GLIFFTOP_LIVE_LINK_SECONDS=N` makes every phase N seconds, for a quick run.
  - `GLIFFTOP_LIVE_SERVER_LOG=<name>` has the gliff-server of each session on the live
    check's screens (the link measurement's, the focus, capture and monitors checks') write its
    debug log to `$XDG_RUNTIME_DIR/<name>.log` on the host, left there to read.
  - To measure a slow link, shape this Mac's ssh traffic with the host first:
    `scripts/shape-link.sh slow <ssh host>` (5 Mbit/s and 20 ms each way) or
    `scripts/shape-link.sh loss <ssh host> [percent]` (that, and packets dropped), through pf
    and dummynet, asking sudo; `scripts/shape-link.sh off` after. `off` flushes every dummynet
    pipe, Network Link Conditioner's too.
  - What it starts on the host carries the run's tag, and whatever of it is left at the end is
    ended (a failure: the test ends its own).
- **Loopback sign-in check** (no host needed): `GLIFFTOP_LIVE_SSHD=1 swift test --no-parallel
  --filter 'LiveSignInTests|LiveForwardTests|LiveSFTPTests|LiveMacroSignInTests|LiveSeparateTests'`
  in `Packages/GliffKit`.
  - It runs the system's sshd as you on a free 127.0.0.1 port, in a temporary directory with
    its own host key, keys, `known_hosts` and `ssh_config`; your own ssh files are never read.
  - Through the askpass helper and the real peer check: an unknown key allowed (added by its
    fingerprint) and denied, an encrypted key's passphrase, Cancel (no signature sent), and a
    banner imitating ssh's words. A user-run sshd has no PAM, so passwords aren't tested.
  - The config's forwards, applied by GliffPorts' `PortsRegistry`: a `LocalForward` on a port
    the test holds, under `ExitOnForwardFailure yes`, fails as in use and leaves the master up
    and a channel working; a free one is forwarded on both loopbacks and carries a TCP
    connection on each.
  - A forward on each loopback carries a TCP connection on both, and cancelling frees the
    port; a cancel once the master is gone is the connection lost; a config with
    `ForwardAgent`, `RemoteCommand` and `RequestTTY` still gives a working channel.
  - The sftp subsystem through a master: INIT is answered with VERSION 3.
  - The separate connection: a key that signs in alone opens it in batch mode, carrying a
    forward and sftp; a key with a passphrase falls back to the shared connection, asking
    nothing; turning the setting off moves a forward on its Mac port while a TCP connection
    through it stays open.
  - Macros through the real ssh, the wrapper run by the login shell: a whole script of the
    largest size and its exit status arrive; the limit holds; a cancel ends a script and its
    child, and one that ignores TERM is gone, with its child, after its limit or a cancel;
    `kill 0` stays in its channel; a `setsid` child survives; and a killed master runs the
    script once.
  - It is off in the gate.
- **Captures:** screenshots, screen recordings and `.gliffrec` stream recordings stay local in
  `.recordings/` (git-ignored).
  - Committing one needs the maintainer's approval of that exact file:
    `scripts/approve-capture.sh <file>` is interactive, and Claude never runs it.
  - `scripts/check-captures.sh` (pre-commit) refuses any staged capture without a matching
    line in `captures.sha256`.
  - Synthetic fixtures and `Glifftop/Assets.xcassets/` are exempt.
- **Watching upstream:** `scripts/check-upstream.sh` (one read-only `gh release list`) says
  whether gliff has released a version newer than the pinned one. Adopting one is the
  maintainer's call; the steps are in CONTRIBUTING.md, "Updating upstream".

## Architecture

```
Glifftop.app   Glifftop/: AppShell (SwiftUI windows, settings) + MacPlatform (AppKit adapters)
GliffKit       Packages/GliffKit/, platform-neutral, one target per module
  GliffMachines   saved machines and their options, as JSON for the app to store; a new tab's
                  options and the tabs' titles
  GliffMacros     a machine's start macros: the wrapper and the text a run sends, one run on a
                  one-shot channel, approvals, the private log, and one window's rules
  GliffPorts      a host's port forwards on its shared connection, the watcher of its
                  listening ports, and what is offered or forwarded unasked
  GliffSession    per-window actor: handshake, reader/writer tasks, acks, resize, input order
  GliffClipboard  offer/request/data/ack/abort state machine, sharing policy (no pasteboard)
  GliffVideo      H.264 → VideoToolbox (2 sessions) → Metal recombine → BGRA texture
  GliffInput      macOS keycode → evdev, key ledger, XKB keymap text, pointer mapping, cursor,
                  focus target, the tab chord, the system shortcuts' tap rules
  GliffFiles      the sftp client and transfers: a session over any byte stream, listings,
                  plans, uploads and downloads, a host's queue, and the temporaries' ledger
  GliffTransport  `Transport` protocol; HostConnections: one ssh ControlMaster per host, each
                  session a channel on it (ChannelTransport) running gliff-server --stdio;
                  BulkRoute: forwards' and files' separate connection, or the shared one
  GliffProtocol   frame header, minimal CBOR, ClientMessage/ServerMessage; pure, no I/O
  GliffSFTP       SFTP v3 packets; pure, no imports
  GliffAskpass    the askpass helper's logic and its wire to the app; the app's helper tool
                  links only this
  GliffTestSupport  test doubles shared by the test targets (ManualClock); never in the product
```

- Dependencies point down only. `GliffProtocol` depends on nothing. `GliffSession` composes
  the others. `GliffMachines` → `GliffMacros` → `GliffTransport`. AppShell never imports
  AppKit; MacPlatform adapts AppKit to the GliffKit interfaces and never uses AppShell's views.
- The `Transport` seam is how integration tests swap ssh for `tools/fake-server`.
- The app holds two `HostConnections`: `AppConnections.shared` (sessions, macros, the port
  watcher, screen lists), which asks through the askpass helper, and
  `AppConnections.separate` (forwards and SFTP), batch mode only.
- **Protocol rules with sharp edges:**
  - Send exactly one `FrameAck` per `VideoFrame`, even when decode fails, and send it after
    the GPU work, not after display.
  - Skip unknown messages and variants.
  - The client allocates odd clipboard transfer ids.
  - Use `BatchMode=yes`, except for a master that asks through the askpass helper
    (`StrictHostKeyChecking` `yes` or `ask`); never `accept-new` or `no`.
- Upstream's Rust at the pinned release is the source of truth for wire behaviour: when in
  doubt, read `crates/gliff-proto/src/{msg,frame,clipboard}.rs` and
  `crates/gliff/src/net.rs`. The pinned source is in cargo's git checkout of gliff-proto.

## Safety

- **Upstream code** enters only through the pinned git rev in `tools/fake-server`
  (`Cargo.lock`). Clones kept for reference are read, never built or run.
- **A test host:** read-only checks are fine. Ask before installing, changing or deleting
  anything there. A live test may set the host's clipboard to a test string, and may make a
  directory under `$XDG_RUNTIME_DIR` and serve it on 127.0.0.1 for a minute; it removes both.
  The files checks copy files of up to 256 MiB, and make a FIFO and a link, in a folder they
  make under `$XDG_RUNTIME_DIR`, and remove it. The link measurement opens terminals and
  downloads zeros from the host for a few minutes, and ends them; its separate-connection test
  also serves zeros on the host's 127.0.0.1, ended with its channel, and copies a 64 MiB file
  in a folder it makes under `$XDG_RUNTIME_DIR` and removes; a server log asked for
  stays under `$XDG_RUNTIME_DIR`. The macro check opens windows on its own virtual screen and
  closes them by address.
- **Pushing:** pushing a work branch and opening its PR is part of the workflow. Ask before
  any other push; never force-push.
- **Third-party code needs the maintainer's OK.** Before installing, adding or first building
  anything not authored by Apple or Anthropic, name it as third-party and ask. That includes
  brew or mise tools, skills, plugins, MCP servers, Rust crates and GitHub Actions. Crate
  build scripts run code on build. Prefer Apple- or Anthropic-only options.
- **Personal details:** never put the user's name, email or hosts in requests to outside
  services.

## Environment

- macOS 27 on Apple Silicon, Xcode 27.2 with the Metal Toolchain, Swift 6.4.
- Rust 1.100 from mise, the first release with Cargo's stable `min-publish-age` cooldown.
- mise's `minimum_release_age` holds back tool versions newer than 24 h.
