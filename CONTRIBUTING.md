# Contributing

Thank you for your interest in Glifftop.

- **Issues are welcome:** bugs, ideas and questions. Please use the issue forms.
- **Pull requests aren't open yet.** For now, open an issue instead and describe the change.
- **Security problems** go through private reporting; see [SECURITY.md](SECURITY.md).

## Building and testing

Building the app needs only Xcode 27.2 and its Metal Toolchain (`xcodebuild
-downloadComponent MetalToolchain`). The full checks need more, once per clone, which
`make setup` does:

- `mise install`: gitleaks, Rust 1.100 and sfw, pinned in `mise.toml`;
- `scripts/install-hooks.sh`: the git hooks in `scripts/git-hooks`;
- `scripts/cargo-net.sh fetch --locked`: the test tooling's Rust crates, through sfw;
- `scripts/check-apple-skills.sh --install`: Apple's Xcode agent skills, for Claude Code.

Then `make test` runs every check: the secret scan, `swift format lint`, the source and project
checks, the scripts' tests, the fake server's build and tests, the fixture drift check, the
encode-fixtures tool's tests, GliffKit's tests, the app build and an iOS compile check of
GliffKit. `make` alone lists the other targets.

`mise install` doesn't put its tools on your shell's `PATH`, so `make` runs the scripts that
need them through `mise exec --`. To run `scripts/test.sh` or `scripts/cargo-net.sh` yourself,
add `mise activate` to your shell, or prefix them with
`MISE_EXEC_AUTO_INSTALL=false mise exec --` as the `Makefile` does (without the variable,
`mise exec` installs a missing tool without asking).

`make kit` runs GliffKit's tests alone, and `make kit FILTER=CBORTests` one suite. The suites
that talk to the fake server are skipped unless `GLIFFTOP_FAKE_SERVER` names its binary, which
`make test` sets. To run them without the whole gate:

```sh
MISE_EXEC_AUTO_INSTALL=false mise exec -- cargo build --locked --manifest-path tools/fake-server/Cargo.toml --target-dir tools/fake-server/target
GLIFFTOP_FAKE_SERVER="$PWD/tools/fake-server/target/debug/glifftop-fake-server" make kit
```

## Updating upstream

The protocol module is checked against golden fixtures that upstream's own Rust
(`gliff-proto`, pinned by commit in `tools/fake-server/Cargo.toml`) generates.

- `scripts/check-upstream.sh` says whether gliff has released a newer version.
- To adopt one: change the `rev` in `tools/fake-server/Cargo.toml` to that release's commit,
  run `scripts/cargo-net.sh update -p gliff-proto` and `scripts/cargo-net.sh fetch --locked`,
  then `make test` (with mise's tools on `PATH`, as above, for these and the commands below).
  The fixture drift check fails on every encoding or video plane that changed: review that
  diff, regenerate them, and update the Swift side until the gate passes. To regenerate them:

  ```sh
  cargo run --quiet --locked --manifest-path tools/fake-server/Cargo.toml -- \
    fixtures Packages/GliffKit/Tests/GliffProtocolTests/Fixtures
  cargo run --quiet --locked --manifest-path tools/fake-server/Cargo.toml -- \
    planes Packages/GliffKit/Tests/GliffVideoTests/Fixtures/synthetic/planes
  ```

  Changed planes also mean new H.264 test streams, encoded by hand with
  `tools/encode-fixtures` ([its README](tools/encode-fixtures/README.md)).

## Releasing

The maintainer releases from their own Mac, with the Developer ID certificate in the keychain
and a notarytool profile (`xcrun notarytool store-credentials`), both named in a git-ignored
`Config/release.local`; the top of `scripts/release.sh` gives its format.

1. Set `MARKETING_VERSION` in `Config/Shared.xcconfig`, and raise `CURRENT_PROJECT_VERSION`,
   in a pull request.
2. `make release` builds, signs and notarizes a DMG into `.build/release/<version>/`, with no
   gate and no release: try it first.
3. From an up-to-date `main` with a clean tree, `make release TAG=v<version>[-suffix]` runs the
   gate, builds again and drafts the GitHub release (a pre-release with a suffix), with the DMG
   and `SHA256SUMS`. It pushes nothing.
4. Read the draft on GitHub and publish it; GitHub then makes the tag at that commit.
   Releases are immutable once published.
5. `make cask TAG=v<version>[-suffix]` opens a pull request on the Homebrew tap,
   [cbyrd01/homebrew-tap](https://github.com/cbyrd01/homebrew-tap), moving its cask to that
   release's version and disk image SHA-256; merge it there.

## The app icon

`Glifftop/AppIcon.icon` is an Icon Composer document (the target's App Icon, `AppIcon`), from
which Xcode builds every platform's icon and appearance. It is a lowercase g whose bowl frames a
tiled desktop:

- the background, a gradient set in `icon.json`, not an image;
- two groups of flat SVG layers on the full 1024 × 1024 canvas, numbered back to front: the g
  (`1-g.svg`), then the three tiles. Each layer is one shape in one colour, with its Dark colour
  in `icon.json`.

The SVGs carry no mask, shadow, gloss or blur: the system adds the shape and Liquid Glass, with
each group's shadow and translucency set in `icon.json`. Clear and Tinted are generated. Edit
the icon in Icon Composer (`open Glifftop/AppIcon.icon`), or preview it from the command line
with its `ictool` (into `.build/`, which git ignores):

```
"/Applications/Xcode.app/Contents/Applications/Icon Composer.app/Contents/Executables/ictool" \
  Glifftop/AppIcon.icon --export-image --output-file .build/icon.png --platform macOS \
  --rendition Default --width 512 --height 512 --scale 1
```

## Things to know

- **Third-party tools.** [mise](https://mise.jdx.dev) installs the pinned tools.
  [Socket Firewall Free](https://socket.dev) (`sfw`) screens every crate download for known
  malware: cargo is offline otherwise, and `scripts/cargo-net.sh` is the only online path.
  sfw is third-party (PolyForm Shield licence), and its telemetry can't be turned off: it
  sends a machine id, package names and versions, and the GitHub organisation from your git
  remotes.
- **Rules.** CLAUDE.md holds the project's engineering rules, for people and for Claude
  Code alike: Swift 6 with strict concurrency, Swift Testing with tests first, `os.Logger`
  only, files of at most 400 lines, the newest macOS only.
- **Claude Code.** The project is built with [Claude Code](https://claude.com/claude-code).
  Its hooks in `.claude/` format and lint Swift after each edit, build before Claude stops,
  and keep Claude's commits behind a code review. They do nothing outside Claude Code.
- **Captures.** Screenshots and recordings stay in `.recordings/` (git-ignored). The
  pre-commit hook refuses one in a commit unless the maintainer has approved that file.
