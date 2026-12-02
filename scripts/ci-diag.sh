#!/bin/bash
# TEMPORARY, never merged: diagnoses the CI timing flakes in GliffTransportTests. Prints the
# runner's CPUs, then runs the transport tests (already built by the gate) RUNS times, with top's
# busiest processes each second over the first seconds of each run.
set -u
runs=${1:-4}
sysctl hw.ncpu hw.memsize 2>&1
cd "$(dirname "$0")/../Packages/GliffKit" || exit 1
out=${RUNNER_TEMP:-/tmp}/ci-diag
mkdir -p "$out"

for ((r = 1; r <= runs; r++)); do
    echo "::group::run $r"
    top -l 6 -s 1 -o cpu -n 14 -stats pid,command,cpu,time,threads >"$out/top-$r.txt" 2>&1 &
    top=$!
    swift test --skip-build --filter GliffTransportTests </dev/null >"$out/test-$r.log" 2>&1
    echo "exit $?"
    wait "$top"
    grep -E '✘ Test .*(failed after|recorded)|Test run with' "$out/test-$r.log" | cut -c1-200
    grep -E 'Test (endlessOutputStopsQuickly|aSilentHelperTimesOut|closeCancelsAStuckWrite|closeFromACancelledTaskDoesNotSpin)\(\) (passed|failed) after' \
        "$out/test-$r.log"
    # Each of top's reports: its load line and its busiest processes (the first is since boot).
    awk '/^Processes:/ { n++ } n > 1 && (/^Load Avg|^CPU usage/ || /^ *[0-9]+ /) { print }' "$out/top-$r.txt"
    echo "::endgroup::"
done
