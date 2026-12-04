# Start macros

Start macros are your own shell scripts, run on the host with `sh` over the same ssh
connection. You add them in a machine's sheet ([Saved machines](connecting.md#saved-machines)),
and each runs at one moment: **Before the session**, **Once the screen exists**, **Only from
Run Macro** or **When I disconnect**. Add Macro starts one from a template, such as Omarchy
Layout (a browser above two terminals on a virtual screen). A script reads `GLIFF_SCREEN`,
`GLIFF_OUTPUT` and the other variables the editor lists.

The first time a macro would run, Glifftop shows its whole script and asks: **Don't Run**,
**Run**, or **Always Run**. This Mac remembers **Always Run** until the script, its moment or
the machine's host changes. A **Before the session** macro can end the connect when it fails
(**Stop the session if this fails**). Connection Info lists this connection's runs, with Stop,
and **Show Log** opens the machine's log (`~/Library/Logs/Glifftop/Macros`, readable only by
you): the result and output of its last 50 runs, kept up to 7 days. With **Run macros
automatically** off (Settings ▸ Macros), only **Connection ▸ Run Macro** runs them.
