# Input

While the window is in front, the keyboard and pointer go to the host. With the pointer over
the toolbar, tab bar or menu bar, ⌘ shortcuts are the Mac's (⌘T, ⌘W, ⌘Q); everything else
still goes to the host, the menus' other ⌘ shortcuts included. **Input ▸ Capture** keeps the
pointer in the picture too. **Input ▸ Release Input** (⇧Esc) gives everything back to the Mac,
as does the Ports popover while it is open. ⇧⌘[ and ⇧⌘] switch tabs even while input is
captured ([Tabs and monitors](tabs-and-monitors.md)). While a session is live, ⌘Q quits only
when held for a second, or pressed again while "Hold ⌘Q to Quit" shows.

A virtual screen, or a headless monitor, draws the host's pointer into the picture, a moment
behind yours, so the Mac's is hidden over it while input is captured (unless the host shows a
pointer shape of its own). **Show the Mac pointer over the host's** in Settings ▸ Input shows
the Mac's too (under Capture, Glifftop's own arrow).

**View ▸ Actual Size** (⌘0) shows a monitor 1:1, turning Scale to Fit off (a virtual screen
follows the window's size already); **View ▸ Scale to
Fit** (⌥⌘0) scales a smaller screen up.

With gliff-server 0.5 or later, the host's Caps Lock follows the Mac's each time the window
takes the keyboard, and when the Mac wakes or unlocks with it captured. Its Num Lock is on, as
a Mac keypad always types digits; the keypad's Clear key is the host's Num Lock, until the
window next takes the keyboard.

## Sending keys from the menu

The toolbar's keyboard menu, and **Input ▸ Send to the Host** in the menu bar, send a chord to
the host with a click, with no permission needed: Super+Tab, Shift+Super+Tab, Super+Space,
Print Screen and Insert. The items name the keys the host receives (⌘ is Super there), with the
Mac chord beside them where there is one, since each host binds them its own way. A chord goes
to the window's own screen, even while its input is released: Glifftop then moves the host's
pointer onto that screen first, as it does when the window comes to the front. The toolbar's
menu also holds the input mode and **Release Input**.

## System shortcuts

⌘Tab and ⌘Space stay the Mac's unless you turn on **Send ⌘Tab and ⌘Space to the host** in
Settings ▸ Input (off by default). It needs the Accessibility permission: with the setting on,
**Allow…** there has macOS ask, and you turn Glifftop on in System Settings ▸ Privacy &
Security ▸ Accessibility. Glifftop then sends them, with ⇧, ⌃ or ⌥ too, to the host while
input is captured: anywhere under Capture, only over the picture under Integrated.

While secure input is on with Glifftop in front (a password field, such as Glifftop's own
sign-in sheet, or another app that keeps secure input on in the background), the Mac keeps
them, and Settings ▸ Input says so.

Known limits:

- A chord pressed just as input leaves the host (within about a twentieth of a second) can
  reach neither the host nor the Mac, so press it again.
- While a launcher's panel that leaves Glifftop in front, such as Raycast's or Alfred's, has
  the keyboard, ⌘Tab and ⌘Space still go to the host.
- The event tap behind the setting exists only while Glifftop is in front with input captured.
  Revoking an app's Accessibility while its tap exists can stop the Mac's keyboard until you
  log out (a macOS bug), so turn the setting off, or switch to another app, before revoking
  Glifftop's by script.
