# Files

Drop files or folders from the Mac on the picture, and they are copied to the host's
Downloads, a name already there getting " 2"; the toolbar and status bar show the copy, with
Cancel.

**Connection ▸ Show Files** (⌥⌘F), or the Files button in the toolbar, opens the host's Files
window: its Home, Downloads, Desktop and Documents, the last folders shown, and **Transfers**,
every copy to or from the host. Drag Mac files onto the list (or onto a folder in it), or use
**Upload…**, and a name already taken asks Replace, Keep Both or Stop, as Finder does. Drag
items out to Finder, or use **Download** (into this Mac's Downloads). **New Folder** and
**Rename** never replace anything. **View ▸ Show Hidden Files** (⇧⌘.) shows dot files.

Copies run one at a time per host, through the host's own `sftp-server`, while a window to the
host is open, and the Mac stays awake until they end. A copy arrives under a temporary name and
takes its own name only when whole, so a stopped one leaves nothing half-written; a lost link
stops it, and **Try Again** starts over what wasn't finished. Only files and folders are
copied: links inside a folder, FIFOs, sockets and devices are skipped and counted. Closing a
window while a copy runs asks first, as does quitting.

Known limits:

- Without the [separate connection](ports.md#a-separate-connection), copies share the
  picture's ssh connection.
- Renaming a file to the same name in another case is refused on a host whose file system
  ignores case.
- A file dragged out to Finder arrives without the quarantine mark that **Download** gives.
