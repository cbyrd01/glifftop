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
- Choosing the screen: one of the host's monitors, the focused one, or a virtual screen that
  follows the window's size.
- A shared clipboard (text, HTML and images, both ways), off until you turn it on.
- Saved machines, each with its options, and reconnecting by itself after a lost link.
- Port forwards: a port that starts listening on the host is offered, one click from
  `localhost` on the Mac. Your ssh config's `LocalForward` lines, a machine's saved ports and
  ports you type are forwarded too, while a window to the host is open, on a connection of
  their own (step 6).
- Several monitors at once (Connection ▸ Show All Monitors), each in a tab or window, the
  pointer handing over between them.
- Files: drop files on the picture to copy them to the host's Downloads, or browse the host
  in a Files window and copy either way, by drag or button, over the same ssh connection as
  forwards.
- Start macros: a saved machine's own shell scripts, run on the host before the session, once
  the screen exists, from Connection ▸ Run Macro or at Disconnect, each asking first.

<img src="docs/media/screensaver.png" width="480" alt="Omarchy's screensaver in Glifftop: the logo's colour gradient, sharp at full chroma">

**Not yet:**

- Forwards the other way (a port on the host reaching the Mac) or a SOCKS proxy: of your ssh
  config's forwards only `LocalForward` lines apply, not `RemoteForward` or `DynamicForward`.
- Signed releases: for now, build it yourself.

**Known, upstream:** Hyprland 0.56.2 shares every cursor image fully transparent, so over a
monitor the Mac arrow shows. A virtual screen draws the host's own pointer into the picture,
as does a monitor of Hyprland's headless backend (`HEADLESS-N`, such as a container's), so
there the Mac pointer is hidden and the host's shows, a frame behind.

A Hyprland config reload on the host resets a virtual screen to the config's default mode.
Omarchy runs one when switching themes and after an update, and by default Hyprland reloads by
itself when its config files are saved. gliff-server 0.4.3 then stops sending pictures: the
window freezes or stays black while the connection stays up. Leaving the window at a clearly
different size brings it back
([omacom/gliff#91](https://github.com/omacom/gliff/issues/91); the open
[omacom/gliff#92](https://github.com/omacom/gliff/pull/92) fixes it).

On Omarchy 4.5.0, a virtual screen shows black for up to about a second each time it's
resized, for example when the tab bar appears or goes: Omarchy's shell hides its wallpaper
and loads it again. Omarchy 4.6.0 doesn't hide it (in its release candidates;
[omacom/omarchy#17229](https://github.com/omacom/omarchy/pull/17229)), and the open
[omacom/omarchy#14084](https://github.com/omacom/omarchy/pull/14084) keeps the old wallpaper
while the new one loads.

## Requirements

- A Mac with Apple silicon and macOS 27. Glifftop supports only the newest major macOS.
- A machine running Hyprland and `gliff-server` 0.4.3, which you can reach with
  `ssh <host>`. Glifftop asks ssh's questions in the window: a host key it doesn't know (Allow
  adds it to `~/.ssh/known_hosts`), a password, a key's passphrase or the host's own question.
  It never accepts a changed host key.
- For a host on your local network, macOS asks once whether Glifftop may use the local
  network, as the ssh it starts counts as Glifftop's own traffic. If that was refused, a
  connect says where to allow it: System Settings ▸ Privacy & Security ▸ Local Network.
- Accessibility, only for **Send ⌘Tab and ⌘Space to the host**: with it on, **Allow…** in
  Settings has macOS ask, and you turn Glifftop on in System Settings ▸ Privacy & Security ▸
  Accessibility.

Tested with gliff-server 0.4.3 and Hyprland 0.56.2 on an NVIDIA RTX 3070 Ti (Vulkan Video
encode).

## Using it

1. Type the ssh destination, as you would after `ssh` (for example `omarchy`, a `Host` in
   your `~/.ssh/config`), pick the screen under **Options**, and connect. **Get Screens**
   lists the host's monitors. Each host you connect to is kept under **Machines**, with its
   options. **Focused Monitor** shows the monitor that has the host's focus when you
   connect; a reconnect brings back the monitor the window showed, unless the host no longer
   has it.

   <img src="docs/media/screen-choice.png" width="480" alt="The Glifftop window: the host omarchy, Options open with the Screen menu listing Focused Monitor, Virtual Screen and two monitors, and omarchy under Machines">
2. While the window is in front, the keyboard and pointer go to the remote computer. With
   the pointer over the toolbar, tab bar or menu bar, ⌘ shortcuts are the Mac's (⌘T, ⌘W,
   ⌘Q); everything else still goes to the remote. **Input ▸ Capture** keeps the pointer in
   the picture too. **Input ▸ Release Input** (⇧Esc) gives everything back to the Mac, as
   does the Ports popover while it is open.

   ⌘Tab and ⌘Space stay the Mac's unless you turn on **Settings ▸ General ▸ Send ⌘Tab and
   ⌘Space to the host** (off by default). It needs the Accessibility permission, and then
   sends them, with ⇧, ⌃ or ⌥ too, to the host while input is captured: anywhere under
   Capture, only over the picture under Integrated. While secure input is on with Glifftop
   in front (a password field: Glifftop's own sign-in sheet, or another app that keeps secure
   input on in the background), the Mac keeps them, and Settings says so. Two limits: a
   chord pressed just as input leaves the host (within about a twentieth of a second) can
   reach neither the host nor the Mac, so press it again; and while a
   launcher's panel that leaves Glifftop in front, such as Raycast's or Alfred's, has the
   keyboard, they still go to the host. The event tap behind it exists only while Glifftop is
   in front with input captured. Revoking an app's Accessibility while its tap exists can stop
   the Mac's keyboard until you log out (a macOS bug), so turn the setting off, or switch to
   another app, before revoking Glifftop's by script.
3. **View ▸ Actual Size** (⌘0) shows the remote 1:1, turning Scale to Fit off; **View ▸ Scale
   to Fit** (⌥⌘0) scales a smaller screen up.
4. **Settings ▸ Clipboard**, or the clipboard button in the toolbar, shares the clipboard,
   after asking. While Glifftop is in front, what you copy on the Mac goes to the remote
   computer, and its copies come to the Mac. A password manager's copies go only at **Shared,
   including passwords**. The button steps through Not shared (grey), Shared (blue) and
   Shared including passwords (orange, with a key).
5. **File ▸ New Tab** (⌘T) opens another session as a tab; **New Window** (⌘N) opens one in
   a window of its own. A machine already open in another tab or window gets a virtual screen
   of its own. Input goes to the tab in front, and the host's focus follows it to that tab's
   screen: the pointer moves there (to where the Mac's pointer is over the picture, else to
   where the host's pointer was), so the window under it takes the keyboard. ⇧⌘[ and ⇧⌘]
   (the keys right of P, wherever the layout puts its brackets) move to the previous or next
   tab, or window, even while input is captured.

   Known limits:
   - An empty screen leaves the keyboard focus on another screen's window until you click or
     use a keybinding; Super+number still works there.
   - Glifftop doesn't fight focus changes made on the host: your own shortcut to another
     monitor, an app taking focus, or someone at the host.
   - Hyprland combines the modifiers of every keyboard, so two tabs to one host share their
     held keys; switching tabs lets go of the old tab's keys first, and the new tab's first
     input waits until the host has them, one round trip when the host is idle.
6. **Connection ▸ Show Ports** (⌥⌘P), or the Ports button in the toolbar, lists the ports
   forwarded to this Mac and those listening on the host. A port that starts listening while
   a window to the host is open shows a notice: **Forward** listens on the same port on this
   Mac (the next free one if it's taken) and **Open** opens it in the browser. Forwards
   listen on this Mac's `127.0.0.1` and `::1` only, and end 10 s after the host's last window
   closes. **Forward new ports automatically** (in Settings and the popover) forwards new
   ports without asking, though never a database or cache port, and stops each once it has
   been gone 10 s. A machine's **Ports forwarded when connected** (in its sheet, ⌘E) are
   forwarded each time it connects.

   **Use a separate connection for port forwards and files** (Settings ▸ Connection, on by
   default) gives forwards and file copies a second ssh connection to each host, so their
   traffic doesn't queue behind the picture's; it is marked as bulk traffic (`af11`, the
   picture's `ef`), for networks such as Wi-Fi that queue by it. It signs in with your key or agent and shows
   no sheet (an agent such as 1Password may still ask, in its own window); a host that would
   ask for a password, a passphrase or an unknown key uses the session's connection until the
   next connect.
   Turning it on or off moves each forward to the other connection on the same Mac port, and
   a TCP connection already through one stays where it is until it closes; so once opened, the
   second connection stays until the host's last window closes, even with the setting off.

   With the setting off, or on such a host, a forward shares the ssh connection with the
   picture, so on a slow link a large download through one can hold the picture back by a
   second or more. On the host,
   `net.ipv4.tcp_notsent_lowat = 131072` (in a file under `/etc/sysctl.d/`) brings that well
   under a second; Linux leaves it unlimited unless set.
7. **Connection ▸ Show All Monitors**, while a window streams, opens the host's other
   monitors: **Show as Tabs** as tabs of that window, **Show as Windows** each in a window of
   its own, behind it. Neither moves the host's pointer or focus. With **Place Windows in the
   Host's Order** (also under Settings ▸ General), Show as Windows puts the host's leftmost
   monitor on the Mac's leftmost display, and so on; extra windows go on the last display.

   Rest the pointer on another monitor's window for a moment (with input in Integrated) and it
   comes to the front: input and the host's focus follow, and the host's pointer lands where
   yours entered.

   Known limits:
   - A host copy on the Mac goes when the window it came from closes, even with other windows
     to that host open.
   - Show All Monitors may open a monitor again whose Focused Monitor window is still
     connecting.
   - The handover moves the host's focus only where the focus follows the pointer (Hyprland's
     `follow_mouse`), as switching windows does.
   - With placement off, windows cascade, and resting the pointer on the uncovered strip of a
     back window hands over too.
   - Each tab or window takes one ssh channel. Past 10 to one host, a further ssh connection
     opens, and it may ask you to sign in.
8. Drop files or folders from the Mac on the picture, and they are copied to the host's
   Downloads, a name already there getting " 2"; the toolbar and status bar show the copy,
   with Cancel. **Connection ▸ Show Files** (⌥⌘F), or the Files button in the toolbar, opens
   the host's Files window: its Home, Downloads, Desktop and Documents, the last folders
   shown, and **Transfers**, every copy to or from the host. Drag Mac files onto the list (or
   onto a folder in it), or use **Upload…**, and a name already taken asks Replace, Keep Both
   or Stop, as Finder does; drag items out to Finder, or use **Download** (into this Mac's
   Downloads). **New Folder** and **Rename** never replace anything. **View ▸ Show Hidden
   Files** (⇧⌘.) shows dot files.

   Copies run one at a time per host, through the host's own `sftp-server`, while a window to
   the host is open, and the Mac stays awake until they end. A copy arrives under a temporary
   name and takes its own name only when whole, so a stopped one leaves nothing half-written;
   a lost link stops it, and **Try Again** starts over what wasn't finished. Only files and
   folders are copied: links inside a folder, FIFOs, sockets and devices are skipped and
   counted. Closing a window while a copy runs asks first, as does quitting.

   Known limits:
   - Without the separate connection (step 6), a large copy shares the ssh connection with
     the picture, which narrows it while a window to the host streams; on a slow link the
     picture can still lag.
   - Renaming a file to the same name in another case is refused on a host whose file system
     ignores case.
   - A file dragged out to Finder arrives without the quarantine mark that **Download** gives.

9. **Start macros**, in a machine's sheet (⌘E): shell scripts of your own that run on the
   host with `sh`, over the same ssh connection, **Before the session**, **Once the screen
   exists**, **Only from Run Macro** or **When I disconnect**. Add Macro starts one from a
   template, such as Omarchy Layout (a browser above two terminals on a virtual screen). A
   script reads `GLIFF_SCREEN`, `GLIFF_OUTPUT` and the other variables the editor lists.

   The first time a macro would run, Glifftop shows its whole script and asks: **Don't Run**,
   **Run**, or **Always Run**, which this Mac remembers until the script, its moment or the
   machine's host changes. A **Before the session** macro can end the connect when it
   fails (**Stop the session if this fails**). Connection Info lists this connection's runs,
   with Stop, and **Show Log** opens the machine's log (`~/Library/Logs/Glifftop/Macros`,
   readable only by you): the result and output of its last 50 runs, kept up to 7 days. With
   **Run macros automatically** off (Settings ▸ General), only Run Macro runs them.

## Build

You need Xcode 27.2 and its Metal Toolchain (`xcodebuild -downloadComponent MetalToolchain`,
or Xcode ▸ Settings ▸ Components). Then open `Glifftop.xcodeproj` and run, or:

```sh
make run    # builds into .build/xcode, then opens the app (quit Glifftop first)
```

`make` alone lists the other targets.

To run the tests and checks, see [CONTRIBUTING.md](CONTRIBUTING.md).

## Updating upstream

The protocol module is checked against golden fixtures that upstream's own Rust
(`gliff-proto`, pinned by commit in `tools/fake-server/Cargo.toml`) generates.

- `scripts/check-upstream.sh` says whether gliff has released a newer version.
- To adopt one: change the `rev` in `tools/fake-server/Cargo.toml` to that release's commit,
  run `scripts/cargo-net.sh update -p gliff-proto` and
  `scripts/cargo-net.sh fetch --locked`, then `scripts/test.sh`. The fixture drift check
  fails on every encoding that changed: review that diff, regenerate the fixtures (the
  command is in CLAUDE.md), and update the Swift side until the gate passes.

## Security

See [SECURITY.md](SECURITY.md) for what Glifftop trusts and how to report a vulnerability.

## License

MIT; see [LICENSE](LICENSE). Gliff's protocol is © its authors, MIT; see [NOTICE](NOTICE).
