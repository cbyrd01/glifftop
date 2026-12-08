# Clipboard

The **Clipboard** setting in Settings ▸ General, or the clipboard button in the toolbar, shares
the clipboard, after asking. While Glifftop is in front, what you copy on the Mac goes to the host,
and the host's copies come to the Mac. A password manager's copies go only at **Shared,
including passwords**. The button steps through Not shared (grey), Shared (blue) and Shared,
including passwords (orange, with a key).

What you copy on the host leaves the Mac's clipboard when the window it came from closes, even
with other windows to that host open.

During a session, when you copy text, HTML or an image on the Mac and on the host at the same
moment, both end up with the host's copy, with gliff-server 0.5 or later. An older host may keep
the Mac's copy while the Mac keeps the host's.
