# Tabs and monitors

## Tabs and windows

**File ▸ New Tab** (⌘T) opens another session as a tab; **New Window** (⌘N) opens one in a
window of its own. A machine already open in another tab or window gets a virtual screen of its
own. Input goes to the tab in front, and the host's focus follows it to that tab's screen: the
pointer moves there (to where the Mac's pointer is over the picture, else to where the host's
pointer was), so the window under it takes the keyboard. ⇧⌘[ and ⇧⌘] (the keys right of P,
wherever the layout puts its brackets) move to the previous or next tab, or window, even while
input is captured.

With gliff-server 0.5 or later, a virtual screen is named `gliff-1`, `gliff-2` and so on, the
lowest number free when it starts: a monitor rule on the host for `gliff-1` applies to the
virtual screen that starts first, and a [macro](macros.md) finds its own in `GLIFF_OUTPUT`.

Known limits:

- An empty screen leaves the keyboard focus on another screen's window until you click or use
  a keybinding; Super+number still works there.
- Glifftop doesn't fight focus changes made on the host: your own shortcut to another monitor,
  an app taking focus, or someone at the host.
- Hyprland combines the modifiers of every keyboard, so two tabs to one host share their held
  keys; switching tabs lets go of the old tab's keys first, and the new tab's first input waits
  until the host has them, one round trip when the host is idle.

## All monitors

**Connection ▸ Show All Monitors**, while a window streams, opens the host's other monitors:
**Show as Tabs** as tabs of that window, **Show as Windows** each in a window of its own,
behind it. Neither moves the host's pointer or focus. With **Place Windows in the Host's
Order** on (in the same menu, or **Place monitor windows in the host's order** in Settings ▸
General),
Show as Windows puts the host's leftmost monitor on the Mac's leftmost display, and so on;
extra windows go on the last display.

Rest the pointer on another monitor's window for a moment (with input in Integrated) and it
comes to the front: input and the host's focus follow, and the host's pointer lands where yours
entered.

Known limits:

- Show All Monitors may open a monitor again whose Focused Monitor window is still connecting.
- The handover moves the host's focus only where the focus follows the pointer (Hyprland's
  `follow_mouse`), as switching windows does.
- With placement off, windows cascade, and resting the pointer on the uncovered strip of a
  back window hands over too.
- Each tab or window takes one ssh channel, and a connection carries at most 10; past that, a
  new one may ask you to sign in ([The host's connection](connecting.md#the-hosts-connection)).
