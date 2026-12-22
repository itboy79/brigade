#!/usr/bin/env bash
# Statistics on a known log:  bash tests/stats_test.sh
set -euo pipefail

S="$(cd "$(dirname "$0")/.." && pwd)/scripts/stats.py"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }
row() { grep -E "^$1 " <<< "$out" | xargs; }

git init -q "$tmp/r" && cd "$tmp/r"
[[ $(python3 "$S") == "no brigade run"* ]] || fail "no log"

mkdir -p .brigade/runs && cat > .brigade/runs/log.csv <<'L'
time,run,ticket,event,sha,risk,model,title
2026-12-22T10:00:00Z,a,1,open,x,,haiku,One
2026-12-22T10:05:00Z,a,1,pass,s1,standard,,
2026-12-22T10:06:00Z,a,1,APPROVE,s1,,,
2026-12-22T10:10:00Z,a,1,merged,s1,,,
2026-12-22T10:00:00Z,a,2,open,x,,sonnet,Two
2026-12-22T10:05:00Z,a,2,pass,s2,high,,
2026-12-22T10:06:00Z,a,2,REFIRE,s2,,,
2026-12-22T10:06:30Z,a,2,REFIRE,s2,,,
2026-12-22T10:08:00Z,a,2,pass,s3,high,,
2026-12-22T10:09:00Z,a,2,APPROVE,s3,,,
2026-12-22T10:30:00Z,a,2,merged,s3,,,
2026-12-22T11:00:00Z,b,1,open,x,,sonnet,Same number in another run
2026-12-22T11:01:00Z,b,1,pass,s4,high,,
2026-12-22T11:02:00Z,b,1,86D,s4,,,
2026-12-22T11:00:00Z,b,2,open,x,,haiku,Still cooking
broken,line
2026-12-22T11:0
L
out=$(mkdir -p sub && cd sub && python3 "$S")
[[ $out == "2 runs, 4 tickets, 3 judged"* ]] || fail "header: $out"
[ "$(row all)" = "all 3 33% 0.33 1 20m" ] || fail "all: $out"
[ "$(row 'risk high')" = "risk high 2 0% 0.50 1 30m" ] || fail "high: $out"
[ "$(row 'model haiku')" = "model haiku 1 100% 0.00 0 10m" ] || fail "haiku: $out"
[ "$(row 'risk unknown')" = "risk unknown 0 - - 0 -" ] || fail "unknown: $out"
[[ $out == *"too few to compare"* ]] || fail "no small-sample warning"

echo "stats: all checks passed"
