# Connecting

Type the ssh destination, as you would after `ssh` (for example `omarchy`, a `Host` in your
`~/.ssh/config`), pick the screen under **Options**, and connect. **Get Screens** lists the
host's monitors. **Focused Monitor** shows the monitor that has the host's focus when you
connect; a reconnect brings back the monitor the window showed, unless the host no longer has
it. When the host has no monitor to show, gliff-server 0.5.1 or later opens a virtual screen
instead.

<img src="media/screen-choice.png" width="480" alt="The Glifftop window: the host omarchy, Options open with the Screen menu listing Focused Monitor, Virtual Screen and two monitors, and omarchy under Machines">

## Signing in

Glifftop runs ssh with your own ssh config, keys and agent, and asks ssh's questions in the
window: a host key it doesn't know (Allow adds it to `~/.ssh/known_hosts`), a password, a key's
passphrase or the host's own question. It never accepts a changed host key.

For a host on your local network, macOS asks once whether Glifftop may use the local network,
as the ssh it starts counts as Glifftop's own traffic. If that was refused, a connect says
where to allow it: System Settings ▸ Privacy & Security ▸ Local Network.

## Saved machines

Each host you connect to is kept under **Machines**. Settings ▸ General holds the options a new
host or machine starts from (Settings ▸ Connection, whether it reconnects), and a machine's sheet
holds its own: its options (a **Clipboard** option there overrides Settings' for that machine),
its **Ports forwarded when connected** ([Ports](ports.md)) and its start macros
([Macros](macros.md)). To open the sheet, choose **Edit…** from the machine's context menu under **Machines**, or, during a session with that
machine, **Connection ▸ Edit Machine…** (⌘E, under the rule for ⌘ shortcuts in
[Input](input.md)).

With **Reconnect automatically** on (Settings ▸ Connection, or the machine's options), a window
reconnects by itself after a lost link. A session the host ends on purpose (gliff-server 0.5
or later, stopped on the host, as at a logout or a reboot) says "The host ended the session."
and isn't reconnected; **Try Again** starts it again.

## The host's connection

Each tab or window is one ssh channel on the host's connection, as are a running macro, a
**Get Screens** listing and, without the [separate connection](ports.md#a-separate-connection),
the Files window and file copies. A connection carries at most 10 (sshd's default
`MaxSessions`). Past that, a new tab or window opens a further ssh connection to the host, and
it may ask you to sign in. The port watcher's channel gives its place up to a tab.
