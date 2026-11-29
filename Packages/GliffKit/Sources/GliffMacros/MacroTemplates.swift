/// A built-in starting point for a macro: choosing one copies its text into a new macro, so an
/// app update never changes a person's macro (spec 8).
public struct MacroTemplate: Sendable {
    public let name: String
    public let moment: MacroMoment
    public let runs: MacroRuns
    /// One line for the editor.
    public let help: String
    public let script: String
    /// Seconds; nil is the moment's default.
    var timeLimit: Int? = nil

    /// A new, unapproved macro with this template's name, moment, runs, limit and text.
    public func macro() -> Macro {
        Macro(name: name, moment: moment, runs: runs, script: script, timeLimit: timeLimit)
    }
}

/// The templates, in the editor's order. All are ASCII, pass `MacroText`, name no host and use
/// Hyprland 0.56's Lua dispatchers only.
public enum MacroTemplates {
    public static let all = [blank, hyprlandBasics, omarchyLayout]

    static let blank = MacroTemplate(
        name: "Blank", moment: .ready, runs: .everyConnect,
        help: "Comments only: what a macro runs with and what it can read.",
        script: """
            # Runs with sh, in your home folder on the host, once the screen exists.
            # Set for it: GLIFF_MOMENT, GLIFF_RECONNECT (1 on a reconnect's try), GLIFF_SCREEN
            # (focused, virtual or monitor), GLIFF_MONITOR (a chosen monitor), GLIFF_OUTPUT and
            # GLIFF_HEADLESS (the server's screen), and HYPRLAND_INSTANCE_SIGNATURE when found.
            # Start a long-lived program detached: setsid program >/dev/null 2>&1 </dev/null &
            # It may run again on every connect, so make it safe to repeat.

            """)

    static let hyprlandBasics = MacroTemplate(
        name: "Hyprland Basics", moment: .ready, runs: .everyConnect,
        help: "On a virtual screen, opens a terminal on its workspace when it is empty.",
        script: #"""
            # On a virtual screen, opens a terminal on its workspace, once.
            # Safe on every connect: does nothing when the workspace already has windows.
            # Needs Hyprland 0.56 or later and jq.
            terminal=kitty                      # your terminal

            [ "${GLIFF_HEADLESS:-0}" = 1 ] || exit 0
            for tool in hyprctl jq; do
              command -v "$tool" >/dev/null 2>&1 || { echo "$tool not found"; exit 127; }
            done

            # hypr "<Lua dispatcher>"
            hypr() { hyprctl dispatch "$1" >/dev/null || { echo "Hyprland refused: $1"; exit 1; }; }

            ws=$(hyprctl -j monitors | jq -r --arg o "$GLIFF_OUTPUT" \
              '.[] | select(.name == $o) | .activeWorkspace.id')
            [ -n "$ws" ] || { echo "no output named $GLIFF_OUTPUT"; exit 1; }
            n=$(hyprctl -j clients | jq --argjson w "$ws" '[.[] | select(.workspace.id == $w)] | length')
            [ "$n" = 0 ] || exit 0

            # A new window opens on the focused workspace: make it this one.
            hypr "hl.dsp.focus({ monitor = \"$GLIFF_OUTPUT\" })"
            hypr "hl.dsp.focus({ workspace = \"$ws\" })"
            hypr "hl.dsp.exec_cmd(\"$terminal\")"

            """#)

    static let omarchyLayout = MacroTemplate(
        name: "Omarchy Layout", moment: .ready, runs: .everyConnect,
        help:
            "A browser across the top, two terminals below; each focus moves the host's pointer, "
            + "and it needs jq, GNU or BusyBox sleep, and Omarchy's launchers.",
        script: #"""
            # Lays out a virtual screen: a browser across the top, two terminals side by side below it.
            # Runs once the screen exists, on every connect. Does nothing on a workspace that already
            # has windows, so it is safe to repeat.
            # Needs Hyprland 0.56 or later, jq, and Omarchy's launchers.

            [ "${GLIFF_HEADLESS:-0}" = 1 ] || exit 0
            for tool in hyprctl jq omarchy-launch-browser omarchy-launch-terminal; do
              command -v "$tool" >/dev/null 2>&1 || { echo "$tool not found"; exit 127; }
            done

            # hypr "<Lua dispatcher>"
            hypr() { hyprctl dispatch "$1" >/dev/null || { echo "Hyprland refused: $1"; exit 1; }; }

            ws=$(hyprctl -j monitors | jq -r --arg o "$GLIFF_OUTPUT" \
              '.[] | select(.name == $o) | .activeWorkspace.id')
            [ -n "$ws" ] || { echo "no output named $GLIFF_OUTPUT"; exit 1; }

            # The workspace's window addresses, one per line.
            windows() {
              hyprctl -j clients | jq -r --argjson w "$ws" '.[] | select(.workspace.id == $w) | .address'
            }

            [ -z "$(windows)" ] || exit 0       # already laid out

            # A new window opens on the focused workspace: make it this one.
            hypr "hl.dsp.focus({ monitor = \"$GLIFF_OUTPUT\" })"
            hypr "hl.dsp.focus({ workspace = \"$ws\" })"

            # Every window's address and workspace, one "address workspace" pair per line.
            all_windows() { hyprctl -j clients | jq -r '.[] | "\(.address) \(.workspace.id)"'; }

            # open_window <launcher>: starts it through Hyprland, in the desktop's environment (a
            # macro's shell has no display), waits up to 15 s for its window, and prints its
            # address. A single-instance program (Ghostty, a browser) opens its window on
            # whichever workspace has focus, so one that opened elsewhere is moved here.
            open_window() {
              known=" $(all_windows | cut -d' ' -f1 | tr '\n' ' ') "
              hypr "hl.dsp.exec_cmd(\"$1\")"
              tries=0
              while [ "$tries" -lt 150 ]; do
                while read -r a on; do
                  case "$known" in *" $a "*) continue ;; esac
                  [ "$on" = "$ws" ] ||
                    hypr "hl.dsp.window.move({ window = \"address:$a\", workspace = \"$ws\", follow = false })"
                  echo "$a"
                  return 0
                done <<EOF
            $(all_windows)
            EOF
                sleep 0.1
                tries=$((tries + 1))
              done
              echo "no window from $1"
              return 1
            }

            # split <window> <d|r>: the next window opens below (d) or right of (r) it.
            split() {
              hypr "hl.dsp.focus({ window = \"address:$1\" })"
              hypr "hl.dsp.layout(\"preselect $2\")"
            }

            top=$(open_window omarchy-launch-browser) || { echo "$top"; exit 1; }

            split "$top" d
            left=$(open_window omarchy-launch-terminal) || { echo "$left"; exit 1; }

            split "$left" r
            right=$(open_window omarchy-launch-terminal) || { echo "$right"; exit 1; }

            hypr "hl.dsp.focus({ window = \"address:$left\" })"

            """#,
        timeLimit: 60)
}
