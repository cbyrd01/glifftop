#!/usr/bin/env bash
# Tests scripts/shape-link.sh with stub sudo, ssh, dscacheutil, dnctl and pfctl on PATH: nothing
# is shaped, and no host is reached. Each stub logs its arguments (and pfctl the rules it reads).
set -uo pipefail
cd "$(dirname "$0")/../.."
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
fail=0
expect() { case "$2" in *"$3"*) ;; *) echo "FAIL: $1: got: $(echo "$2" | head -8)"; fail=1 ;; esac; }
refute() { case "$2" in *"$3"*) echo "FAIL: $1"; fail=1 ;; esac; }

mkdir "$T/bin"
cat >"$T/bin/sudo" <<'EOF'
#!/bin/sh
echo "sudo $*" >>"$STUB_LOG"
exec "$@"
EOF
cat >"$T/bin/ssh" <<'EOF'
#!/bin/sh
[ "$1" = -G ] || { echo "ssh: only -G is stubbed" >&2; exit 9; }
printf 'user someone\nhostname %s\nport %s\n' "$STUB_HOSTNAME" "${STUB_PORT:-22}"
EOF
cat >"$T/bin/dscacheutil" <<'EOF'
#!/bin/sh
echo "dscacheutil $*" >>"$STUB_LOG"
for a in $STUB_V4; do printf 'name: x\nip_address: %s\n\n' "$a"; done
for a in $STUB_V6; do printf 'name: x\nipv6_address: %s\n\n' "$a"; done
EOF
cat >"$T/bin/dnctl" <<'EOF'
#!/bin/sh
echo "dnctl $*" >>"$STUB_LOG"
EOF
cat >"$T/bin/pfctl" <<'EOF'
#!/bin/sh
echo "pfctl $*" >>"$STUB_LOG"
case " $* " in
  *" -f - "*) sed 's/^/rule: /' >>"$STUB_LOG" ;;
  *" -E "*) printf 'pf enabled\nToken : %s\n' "${STUB_TOKEN:-4242}" >&2 ;;
  *" -s info "*) echo "Status: ${STUB_PF:-Disabled} for 0 days 00:01:00" ;;
esac
EOF
chmod +x "$T/bin/"*

# run ARGS...: the script with the stubs, its output (both streams) and then "rc=N".
run() {
    : >"$T/log"
    out=$(STUB_LOG="$T/log" SHAPE_LINK_TOKEN="$T/token" PATH="$T/bin:/usr/bin:/bin" \
        scripts/shape-link.sh "$@" 2>&1)
    local rc=$?
    echo "$out"
    echo "rc=$rc"
}
log() { cat "$T/log"; }

export STUB_HOSTNAME=box.example STUB_V4="192.0.2.7" STUB_V6="2001:db8::7" STUB_PORT=2222
out=$(run slow omarchy)
expect "slow succeeds" "$out" "rc=0"
expect "slow says so" "$out" "shaping on: slow"
expect "the name is looked up" "$(log)" "dscacheutil -q host -a name box.example"
expect "inbound pipe" "$(log)" "dnctl pipe 1 config bw 5Mbit/s delay 20"
expect "outbound pipe" "$(log)" "dnctl pipe 2 config bw 5Mbit/s delay 20"
refute "no loss when slow" "$(log)" "plr"
expect "rules go to the anchor" "$(log)" "pfctl -q -a com.apple/glifftop -f -"
expect "IPv4 in, on ssh's port" "$(log)" "rule: dummynet in quick proto tcp from 192.0.2.7 port 2222 to any pipe 1"
expect "IPv4 out" "$(log)" "rule: dummynet out quick proto tcp from any to 192.0.2.7 port 2222 pipe 2"
expect "IPv6 in" "$(log)" "rule: dummynet in quick proto tcp from 2001:db8::7 port 2222 to any pipe 1"
expect "IPv6 out" "$(log)" "rule: dummynet out quick proto tcp from any to 2001:db8::7 port 2222 pipe 2"
expect "pf enabled with a token" "$(log)" "pfctl -E"
expect "the token is kept" "$(cat "$T/token" 2>/dev/null)" "4242"

export STUB_PF=Enabled
out=$(run loss omarchy 3)
expect "loss succeeds" "$out" "rc=0"
expect "loss names its rate" "$out" "shaping on: loss (3% loss)"
expect "3% is a rate of 0.03 each way" "$(log)" "dnctl pipe 1 config bw 5Mbit/s delay 20 plr 0.0300"
expect "and outbound" "$(log)" "dnctl pipe 2 config bw 5Mbit/s delay 20 plr 0.0300"
refute "a kept token isn't taken again" "$(log)" "pfctl -E"

out=$(run loss omarchy)
expect "loss defaults to 1%" "$(log)" "plr 0.0100"

# A token kept from before pf was disabled (a reboot, pfctl -d) is stale: pf is enabled again.
export STUB_PF=Disabled STUB_TOKEN=5151
out=$(run slow omarchy)
expect "pf off with a kept token is enabled again" "$(log)" "pfctl -E"
expect "and the new token kept" "$(cat "$T/token" 2>/dev/null)" "5151"
STUB_PF=Enabled STUB_TOKEN=4242

out=$(run loss omarchy lots)
expect "a rate that isn't a number" "$out" "rc=2"
refute "nothing changed for it" "$(log)" "dnctl"

out=$(run loss omarchy 100.5)
expect "a rate over 100%" "$out" "rc=2"

out=$(run off)
expect "off succeeds" "$out" "rc=0"
expect "the anchor is emptied" "$(log)" "pfctl -q -a com.apple/glifftop -F all"
expect "the pipes go" "$(log)" "dnctl -q flush"
expect "the token is given back" "$(log)" "pfctl -X 5151"
[ ! -e "$T/token" ] || { echo "FAIL: the token file outlived off"; fail=1; }
out=$(run off)
expect "off twice is fine" "$out" "rc=0"
refute "with no token, none is given back" "$(log)" "pfctl -X"

STUB_HOSTNAME=198.51.100.9
out=$(run slow omarchy)
expect "an address as the hostname" "$(log)" "from 198.51.100.9 port 2222"
refute "isn't looked up" "$(log)" "dscacheutil"
STUB_HOSTNAME=2001:db8::9
out=$(run slow omarchy)
expect "an IPv6 address as the hostname" "$(log)" "from 2001:db8::9 port 2222"

STUB_HOSTNAME=box.example STUB_V4="" STUB_V6=""
out=$(run slow omarchy)
expect "a name with no address fails" "$out" "rc=1"
expect "and says why" "$out" "no address"
refute "before shaping anything" "$(log)" "dnctl"

expect "no arguments is a usage error" "$(run)" "usage:"
expect "an unknown mode" "$(run fast omarchy)" "usage:"
expect "slow needs a host" "$(run slow)" "usage:"
expect "an option is no host" "$(run slow -oProxyCommand=x)" "usage:"
run off >/dev/null
exit $fail
