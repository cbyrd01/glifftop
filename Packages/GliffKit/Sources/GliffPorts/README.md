# GliffPorts

The module for a host's port forwards and the ports it offers. It holds the module's logger.

- **The watcher's command** (`PortWatchCommand`): one shell line, run on a channel, that prints
  the person's listening TCP sockets from `/proc/net/tcp{,6}` and their names from `ss`, a
  frame each time they change, and ends with its channel.
- **Its parser** (`PortListParser`, `PortFrameReader`): reads that untrusted output a chunk at
  a time into `PortFrame`s of `ListeningSocket`s, with caps on frame size and unframed output.
  Numbers come only from the kernel's rows; a name only labels a socket those rows listed.
- **What is offered** (`PortFilter`, `RemotePort`): the person's own ports, one entry each,
  split into available and other, never gliff's own server or sshd; a forward goes where the
  socket listens.
- **Which Mac port** (`LocalPortChooser`): the remembered or remote number when free, else
  counting up, else one the system picks; the loopback check is injected. `start(for:)` is
  where it starts with nothing remembered.
- **What is forwarded unasked** (`AutomaticPortPolicy`): only with names, never a database or
  cache port.
- **A host's forwards** (`HostPorts`, `PortsRegistry`, `PortsHold`, `PortsSnapshot`): one actor
  per destination while a window holds it, on a passive lease it never opens; forwards wait
  through a reconnect, move when their Mac port is taken (the row says which it asked for),
  and are cancelled 10 s after the last hold ends. A port the config forwards is the config's,
  but for one typed on a Mac port of its own; an automatic forward saved is the machine's; a
  forward the person stops while a hold saves its port stays stopped until the next
  attachment, or until no hold saves it.
- **Forwards on the separate connection** (`HostPorts+Separate`): the registry takes a
  `BulkRoute` (`init(connections:)` is one with no separate connection). Forwards are applied
  only while attached to the shared connection; with the route's setting on, each goes on a
  lease of the separate connection, taken at the first forward (with no asker, so in batch
  mode) and held until the ports end or that connection does. A take that fails marks the host
  shared only and the forward goes on the shared one; a cancelled take leaves forwards waiting.
  A lost shared connection keeps the separate one's forwards; a lost separate connection
  makes its forwards wait and applies them again at once, on a new separate connection or the
  shared one. At the next attachment a config forward stays only while the config keeps its
  line; one whose cancel is refused stays as a manual forward.
  Stops and the end cancel each forward on its own connection.
- **The setting's move** (`HostPorts+Move`): the registry follows the route's setting, and each
  host's ports move their active forwards to the connection it picks, one at a time: cancelled
  on the old connection, then forwarded on the new before any other waiting forward, at the
  same Mac port and loopbacks with no loopback check, once: if the new connection is lost on
  the way, the next apply (still first) checks the port, so the forward moves only when
  something else holds it. A refused cancel leaves a forward where it is; a port ssh refuses
  is applied as after a reconnect. A change while detached moves them at the next attachment.
- **The watcher and offers** (`HostPorts+Watcher`, `HostPorts+Offers`, `PortNotice`): the
  watcher runs on a spare place that yields to a tab, restarts with a back-off and stops after
  five failures in a row; a port that appears after the first frame is offered with a notice,
  or forwarded under the automatic setting (the registry's) until frames have shown it gone
  10 s. A frame cut at 64 sockets shows no port gone. Only a forward to the host itself
  (`localhost` or a loopback address) takes one of its ports; the ports go from view when the
  watcher stops, and an offer not answered comes back with its port. Detection is idle while
  not attached, and stopped only once the watcher gave up.
- **The popover's text** (`PortsText`): a forward's Mac address (`localhost:P` on both
  loopbacks, `127.0.0.1:P` on IPv4 alone), the page it opens, a destination (the port alone on
  the host itself), and a forward's row by its id.
- **The notice a window shows** (`ShownNotice`): the last new one (an offer naming a port no
  earlier offer named, or a forward's notice not there before), else the one shown while it
  lasts, else the last; nothing is new in a window's first snapshot.

- **Imports:** Foundation, `os`, `Synchronization` and GliffTransport only. POSIX calls come
  through Foundation's re-export of Darwin.
- **Must not import:** GliffSession, GliffVideo, GliffInput, GliffClipboard, GliffMachines,
  AppKit, UIKit or SwiftUI.
- **Logging:** counts and kinds only. Never a port number, address, destination, process name
  or config line.
