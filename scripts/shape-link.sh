#!/usr/bin/env bash
# Shapes this Mac's ssh traffic with one host, both ways, for a measurement such as the live
# check's LiveLinkTests:
#   scripts/shape-link.sh slow HOST         5 Mbit/s and 20 ms each way (40 ms more round trip)
#   scripts/shape-link.sh loss HOST [PCT]   the same, and PCT% of packets dropped each way
#                                           (default 1)
#   scripts/shape-link.sh off               everything back as it was
# HOST is an ssh destination, connected to directly: its address and port come from `ssh -G`,
# and every address its name has (IPv4 and IPv6) is shaped. Only TCP with that port is touched,
# through pf's com.apple/glifftop anchor, which the system's `dummynet-anchor "com.apple/*"`
# covers, into dummynet pipes 1 and 2. `off` flushes every dummynet pipe, Network Link
# Conditioner's included. Run it as yourself: it asks sudo for dnctl and pfctl.
set -euo pipefail
token=${SHAPE_LINK_TOKEN:-"$(cd "$(dirname "$0")/.." && pwd)/.build/shape-link.token"}

usage() { echo "usage: $0 slow HOST | loss HOST [PCT] | off" >&2; exit 2; }

pipes() {
  sudo dnctl pipe 1 config bw 5Mbit/s delay 20 "$@"
  sudo dnctl pipe 2 config bw 5Mbit/s delay 20 "$@"
}

mode=${1:-}
case "$mode" in
  slow|loss)
    host=${2:-}
    [ -n "$host" ] && [ "${host#-}" = "$host" ] || usage
    pct=""
    if [ "$mode" = loss ]; then
      pct=${3:-1}
      [[ "$pct" =~ ^[0-9]+(\.[0-9]+)?$ ]] && awk -v p="$pct" 'BEGIN { exit !(p <= 100) }' || {
        echo "PCT is a number from 0 to 100, such as 3" >&2
        exit 2
      }
    fi
    config=$(ssh -G "$host" 2>/dev/null)
    name=$(awk '$1 == "hostname" { print $2; exit }' <<<"$config")
    port=$(awk '$1 == "port" { print $2; exit }' <<<"$config")
    if [[ "$name" =~ ^[0-9]+(\.[0-9]+){3}$ || "$name" == *:* ]]; then
      addresses=$name
    else
      addresses=$(dscacheutil -q host -a name "$name" | awk '/^ip(v6)?_address:/ { print $2 }' | sort -u)
    fi
    [ -n "$addresses" ] && [ -n "$port" ] || { echo "no address found for $host" >&2; exit 1; }
    if [ "$mode" = loss ]; then
      pipes plr "$(awk -v p="$pct" 'BEGIN { printf "%.4f", p / 100 }')"
    else
      pipes
    fi
    for address in $addresses; do
      printf 'dummynet in quick proto tcp from %s port %s to any pipe 1\n' "$address" "$port"
      printf 'dummynet out quick proto tcp from any to %s port %s pipe 2\n' "$address" "$port"
    done | sudo pfctl -q -a com.apple/glifftop -f -
    # pf counts who asked for it: the token is this script's claim, given back by `off`. One
    # kept while pf is off (a reboot, `pfctl -d`) is stale, and replaced.
    if [ ! -s "$token" ] || ! sudo pfctl -s info 2>/dev/null | grep -q '^Status: Enabled'; then
      mkdir -p "$(dirname "$token")"
      sudo pfctl -E 2>&1 | awk '/^Token/ { print $3 }' >"$token"
    fi
    echo "shaping on: $mode${pct:+ ($pct% loss)}"
    ;;
  off)
    [ $# -eq 1 ] || usage
    sudo pfctl -q -a com.apple/glifftop -F all || true
    sudo dnctl -q flush || true
    if [ -s "$token" ]; then sudo pfctl -X "$(cat "$token")" || true; fi
    rm -f "$token"
    echo "shaping off"
    ;;
  *) usage ;;
esac
