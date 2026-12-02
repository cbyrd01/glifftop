#!/bin/bash
# TEMPORARY, never merged: diagnoses the CI timing flakes in GliffTransportTests. Prints the
# runner's CPUs, then runs the transport tests (already built by the gate) RUNS times, sampling the
# test process three times during its first seconds, and prints what the cooperative pool's
# threads were doing.
set -u
runs=${1:-4}
sysctl hw.ncpu hw.activecpu hw.physicalcpu hw.logicalcpu hw.perflevel0.logicalcpu hw.memsize 2>&1
cd "$(dirname "$0")/../Packages/GliffKit" || exit 1
out=${RUNNER_TEMP:-/tmp}/ci-diag
mkdir -p "$out"

# cooperative FILE: each cooperative-pool thread's call tree, lines of at least 40 samples.
cooperative() {
    awk '
        /^Call graph:/ { graph = 1; next }
        graph && /^Total number in stack/ { exit }
        graph && /^    [0-9]+ Thread_/ { keep = ($0 ~ /cooperative/); if (keep) n++ }
        graph && keep {
            line = $0; count = line; gsub(/^[ +!:|]*/, "", count); split(count, f, " ")
            if (f[1] + 0 >= 40) print substr(line, 1, 220)
        }
        END { print "cooperative threads seen: " n + 0 }
    ' "$1"
}

for ((r = 1; r <= runs; r++)); do
    echo "::group::run $r"
    swift test --skip-build --filter GliffTransportTests </dev/null >"$out/test-$r.log" 2>&1 &
    runner=$!
    pid=
    for _ in $(seq 1 400); do
        pid=$(pgrep -n -f 'GliffTransportTests --testing-library swift-testing' || true)
        [ -n "$pid" ] && break
        sleep 0.02
    done
    echo "test process: ${pid:-none}"
    for s in 1 2 3; do
        [ -n "$pid" ] && sample "$pid" 1 -file "$out/sample-$r-$s.txt" >/dev/null 2>&1
    done
    wait "$runner"
    echo "exit $?"
    grep -E '✘ Test .*(failed after|recorded)|Test run with' "$out/test-$r.log" | cut -c1-200
    grep -E 'Test (endlessOutputStopsQuickly|aSilentHelperTimesOut|closeCancelsAStuckWrite|closeFromACancelledTaskDoesNotSpin)\(\) (passed|failed) after' \
        "$out/test-$r.log"
    for s in 1 2 3; do
        f="$out/sample-$r-$s.txt"
        [ -f "$f" ] || { echo "sample $s: none"; continue; }
        echo "--- sample $s, cooperative threads"
        cooperative "$f"
        echo "--- sample $s, heaviest stack tops"
        awk '/^Sort by top of stack/ { on = 1; next } on && !NF { exit } on { print; if (++n == 20) exit }' "$f"
    done
    echo "::endgroup::"
done
