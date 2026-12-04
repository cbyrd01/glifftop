# Ports

**Connection ▸ Show Ports** (⌥⌘P), or the Ports button in the toolbar, lists the ports
forwarded to this Mac, with **Open** (in the browser) and **Stop**, and those listening on the
host, with **Forward**. **Forward** listens on the same port on this Mac, or from 8000 for a
host port under 1024, counting up to the next free one if that's taken. Forwards listen on this
Mac's `127.0.0.1` and `::1` only, and end 10 s after the host's last window closes.

A port that starts listening while a window to the host is open also brings a notice, with
**Forward** and **Ignore**:

- With the status bar off (the default), the notice shows over the bottom of the picture for
  8 s. While input is captured, a click there goes to the host: press ⇧Esc first, or use the
  Ports popover.
- **View ▸ Show Status Bar** (⌘/) keeps the newest notice in the status bar until you answer
  it.

**Forward new ports automatically** (Settings ▸ Connection, and the popover) forwards new ports
without asking, though never a database or cache port, and stops each once it has been gone 10 s. A
machine's **Ports forwarded when connected**, in its sheet
([Saved machines](connecting.md#saved-machines)), are forwarded each time it connects. Your ssh
config's `LocalForward` lines are forwarded too, except one on a Mac port under 1024 or a unix
socket; `RemoteForward` and `DynamicForward` aren't. The popover lists each line it doesn't
apply.

## A separate connection

**Use a separate connection for port forwards and files** (Settings ▸ Connection; on by
default) gives forwards and file copies a second ssh connection to each host, so their traffic
doesn't queue behind the picture's. It marks that traffic as bulk (`af11`; the picture's is
`ef`), for networks such as Wi-Fi that queue by it. It signs in with your key or agent and shows no
sheet (an agent such as 1Password may still ask, in its own window); a host that would ask for
a password, a passphrase or an unknown key uses the session's connection until the next
connect.

Turning it on or off moves each forward to the other connection on the same Mac port, and a TCP
connection already through one stays where it is until it closes; so once opened, the second
connection stays until the host's last window closes, even with the setting off.

With the setting off, or on such a host, forwards and file copies share the ssh connection with
the picture. A large copy runs slower while a window to the host streams, and on a slow link a
large download through a forward can hold the picture back by a second or more.
On the host, `net.ipv4.tcp_notsent_lowat = 131072` (in a file under `/etc/sysctl.d/`) brings
that well under a second; Linux leaves it unlimited unless set.
