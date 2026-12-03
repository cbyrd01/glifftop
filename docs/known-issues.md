# Known issues

These come from upstream (Hyprland, gliff-server and Omarchy) and show in Glifftop.

## The pointer

Hyprland 0.56.2 shares every cursor image fully transparent, so over a monitor the Mac arrow
shows. A virtual screen draws the host's own pointer into the picture, as does a monitor of
Hyprland's headless backend (`HEADLESS-N`, such as a container's), so there the Mac pointer is
hidden and the host's shows, a frame behind.

## A config reload freezes a virtual screen

A Hyprland config reload on the host resets a virtual screen to the config's default mode.
Omarchy runs one when switching themes and after an update, and by default Hyprland reloads by
itself when its config files are saved. gliff-server 0.4.3 then stops sending pictures: the
window freezes or stays black while the connection stays up. Leaving the window at a clearly
different size brings it back
([omacom/gliff#91](https://github.com/omacom/gliff/issues/91); the open
[omacom/gliff#92](https://github.com/omacom/gliff/pull/92) fixes it).

## Black at each resize on Omarchy 4.5.0

On Omarchy 4.5.0, a virtual screen shows black for up to about a second each time it's
resized, for example when the tab bar appears or goes: Omarchy's shell hides its wallpaper and
loads it again. Omarchy 4.6.0 doesn't hide it (in its release candidates;
[omacom/omarchy#17229](https://github.com/omacom/omarchy/pull/17229)), and the open
[omacom/omarchy#14084](https://github.com/omacom/omarchy/pull/14084) keeps the old wallpaper
while the new one loads.

## A virtual screen doesn't resize on Hyprland 0.57

On Hyprland 0.57 or later with a Lua config, as Omarchy 4.6.0's release candidates have, a
virtual screen keeps the size and scale it started with. Resizing the window, changing Text
Size or moving the window to a display of another scale changes nothing on the host: the
picture keeps streaming, scaled into the window. gliff-server 0.4.3 asks Hyprland for the new
mode with `hyprctl keyword monitor`, which 0.57 refuses as `unknown request` for a Lua config,
and doesn't fall back to `eval hl.monitor(…)` on that answer. A mirror of a monitor isn't
affected. The open [omacom/gliff#110](https://github.com/omacom/gliff/pull/110) and
[omacom/gliff#132](https://github.com/omacom/gliff/pull/132) each fix it, for a host whose
gliff release includes one of them.
