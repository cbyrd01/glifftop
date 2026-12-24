# Glifftop

**An unofficial native Mac client for [Gliff](https://github.com/omacom/gliff)**, the
remote desktop for Hyprland and Omarchy. Not affiliated with the Gliff project.

Glifftop connects over ssh to a machine running the stock `gliff-server` and shows its
desktop in a native macOS window.

<picture>
  <source media="(prefers-reduced-motion: reduce)" srcset="docs/media/virtual-screen.png">
  <img src="docs/media/demo.gif" alt="A quick tour of Glifftop connected to omarchy">
</picture>

The name combines *gliff*, the Scots word for a glimpse, with *desktop* and *clifftop*.

## Status: preview

**Works:**

- Connecting over ssh, with your own ssh config, keys and agent. ssh's questions come up in
  the window: a new host's key to allow or deny, a password, or a key's passphrase.
- Sharp 4:4:4 colour: H.264 decoded with VideoToolbox and recombined on the GPU.
- Keyboard and pointer capture with your own keyboard layout, and the remote cursor shape.
- Two input modes: Integrated (⌘ shortcuts over the toolbar are the Mac's) and Capture (the
  pointer kept in the picture).
- ⌘Q held to quit while a session is live.
- ⌘Tab and ⌘Space sent to the host while input is captured, under a setting that needs
  Accessibility.
- An Input menu in the toolbar that sends Super+Tab, Shift+Super+Tab, Super+Space, Print
  Screen and Insert to the host with a click, no permission needed.
- Choosing the screen: one of the host's monitors, the focused one, or a virtual screen that
  follows the window's size.
- A shared clipboard (text, HTML and images, both ways), off until you turn it on.
- Saved machines, each with its options, and reconnecting by itself after a lost link.
- Port forwards to `localhost` on the Mac, while a window to the host is open: new ports on the
  host offered as they appear, your ssh config's `LocalForward` lines, a machine's saved ports
  and ports you type.
- Several monitors at once (Connection ▸ Show All Monitors), each in a tab or window, the
  pointer handing over between them.
- Files: drop files on the picture to copy them to the host's Downloads, or browse the host
  in a Files window and copy either way.
- Start macros: a saved machine's own shell scripts, run on the host at the moments you choose,
  each asking first.

<img src="docs/media/screensaver.png" width="480" alt="Omarchy's screensaver in Glifftop: the logo's colour gradient, sharp at full chroma">

**Not yet:**

- Forwards the other way (a port on the host reaching the Mac) or a SOCKS proxy: of your ssh
  config's forwards only `LocalForward` lines apply, not `RemoteForward` or `DynamicForward`.

**Known, upstream:** the host's pointer, a freeze after a Hyprland config reload, black at each
resize on Omarchy 4.5.0, and, with gliff-server 0.4.3, a virtual screen that never resizes on
Hyprland 0.57 (Omarchy 4.6.0); see [docs/known-issues.md](docs/known-issues.md).

## Requirements

- A Mac with Apple silicon and macOS 27. Glifftop supports only the newest major macOS.
- A machine running Hyprland and `gliff-server` 0.5.0 or later, which you can reach with
  `ssh <host>`. 0.4.3 works too, except that the host's Caps Lock and Num Lock don't follow
  the Mac's, copies that cross may swap, and a session the host ends is reconnected.
- For a host on your local network, the Local Network permission, which macOS asks for on the
  first connect ([docs/connecting.md](docs/connecting.md#signing-in)).
- Accessibility, only for **Send ⌘Tab and ⌘Space to the host**
  ([docs/input.md](docs/input.md#system-shortcuts)).

Tested with gliff-server 0.4.3 on Hyprland 0.56.2 and 0.5.0 on Hyprland 0.57.2, on an NVIDIA
RTX 3070 Ti (Vulkan Video encode). In containers on the same GPU, tested with both on Omarchy
4.6.0 and with 0.5.1 on Omarchy 4.6.3 (each Hyprland 0.57.2).

## Install

With [Homebrew](https://brew.sh):

```sh
brew install --cask cbyrd01/tap/glifftop
```

Or by hand: releases are on [GitHub](https://github.com/cbyrd01/glifftop/releases), as a disk image:
open it and drag Glifftop to Applications. Each is signed with a Developer ID and notarized by
Apple, and its `SHA256SUMS` holds the disk image's SHA-256. Early releases are marked
pre-release. To build it yourself instead, see [Build](#build).

## Getting started

1. Type the ssh destination, as you would after `ssh` (for example `omarchy`, a `Host` in
   your `~/.ssh/config`).
2. Pick the screen under **Options**: the focused monitor, a virtual screen, or one of the
   host's monitors once **Get Screens** has listed them.
3. Connect. While the window is in front, the keyboard and pointer go to the host; ⇧Esc
   (**Input ▸ Release Input**) gives them back to the Mac.

## Documentation

The same list is the guide's contents page, [docs/README.md](docs/README.md), which
**Help ▸ Glifftop Help** opens.

- [Connecting](docs/connecting.md): screens, signing in, saved machines and reconnecting.
- [Input](docs/input.md): Integrated and Capture, sending ⌘Tab, ⌘Space and other keys, and the
  view's size.
- [Clipboard](docs/clipboard.md): sharing the clipboard, with or without passwords.
- [Tabs and monitors](docs/tabs-and-monitors.md): tabs, windows, Show All Monitors and the
  host's focus.
- [Ports](docs/ports.md): port forwards, new ports on the host, and the separate connection.
- [Files](docs/files.md): drops on the picture, the Files window and copies.
- [Start macros](docs/macros.md): a machine's scripts, when they run, and their log.
- [Known issues](docs/known-issues.md): upstream bugs that show in Glifftop.

## Build

You need Xcode 27.3 and its Metal Toolchain (`xcodebuild -downloadComponent MetalToolchain`,
or Xcode ▸ Settings ▸ Components). Then open `Glifftop.xcodeproj` and run, or:

```sh
make run    # builds into .build/xcode, then opens the app (quit Glifftop first)
```

`make` alone lists the other targets.

To run the tests and checks, or adopt a new gliff release, see
[CONTRIBUTING.md](CONTRIBUTING.md).

## Security

See [SECURITY.md](SECURITY.md) for what Glifftop trusts and how to report a vulnerability.

## License

MIT; see [LICENSE](LICENSE). Glifftop ports parts of Gliff and uses
[gliff-win](https://github.com/wynandt/gliff-win)'s XKB keymap, both MIT; [NOTICE](NOTICE)
lists each and carries their licences.
