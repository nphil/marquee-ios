#!/bin/bash
# Runs every UI test the Linux PC's simulator can (run.sh names the few it cannot), in portions: about 3.5 hours.
#
#   APP=path/Marquee.app tools/ui-tests-linux/all.sh
#
# Start it again after an interruption or a fix: only tests without a result run. Results are in
# build/ui-tests-all/results.txt; take a test's lines out of it to run the test again. A portion with a failure keeps
# its pictures, log and recordings in a folder beside it. Other checkouts get the simulator between portions.
set -uo pipefail
cd "$(dirname "$0")/../.."
folder=build/ui-tests-all
results=$folder/results.txt
mkdir -p "$folder"
touch "$results"

python3 tools/ui-shards.py 6 2>/dev/null | python3 -c '
import json, sys
for shard in json.load(sys.stdin)["include"]:
    for kind in ("standard", "accessibility"):
        tests = [test for test in shard[kind].split() if not test.startswith(("Remote", "BackupPicker"))]
        if tests: print(shard["shard"], kind, *tests)' >"$folder/plan"

missing() {
    local test
    for test in "$@"; do
        grep -qE "MarqueeUITests\.${test%/*} ${test#*/}\]' (passed|failed|skipped)" "$results" || echo "$test"
    done
}

# The second round takes what a portion left without a result.
for round in 1 2; do
    while read -r shard kind tests; do
        left=$(missing $tests)
        [ -n "$left" ] || continue
        out=$folder/$shard-$kind-$round
        rm -rf "$out"
        large=
        [ "$kind" = standard ] || large=1
        # Exit code 3: a game or a stream has the PC.
        until LARGE_TEXT=$large OUT=$PWD/$out timeout 7500 tools/ui-tests-linux/run.sh $left </dev/null; [ $? -ne 3 ]; do
            sleep 600
        done
        echo "$shard $kind, $(date '+%d %b %H:%M')" >>"$results"
        grep -aE "^Test Case .*(passed|failed|skipped)|error: -" "$out/log" | cut -c1-300 >>"$results"
        grep -qaE "^Test Case .*failed" "$out/log" || rm -rf "$out"
        sleep 60
    done <"$folder/plan"
done

echo "$(grep -c "' passed (" "$results") passed, $(grep -c "' failed (" "$results") failed"
grep "' failed (" "$results"
left=$(missing $(cut -d' ' -f3- "$folder/plan"))
[ -z "$left" ] || printf 'No result:\n%s\n' "$left"
! grep -q "' failed (" "$results" && [ -z "$left" ]
