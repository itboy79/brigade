#!/usr/bin/env bash
# Runs the whole station cycle on a throwaway repo:  bash tests/station_test.sh
set -euo pipefail

S="$(cd "$(dirname "$0")/.." && pwd)/scripts/station.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t

fail() { echo "FAIL: $*" >&2; exit 1; }
refuses() { # refuses <expected message> <args...>
  local want=$1 out; shift
  if out=$(bash "$S" "$@" 2>&1); then fail "accepted: $*"; fi
  [[ $out == *"$want"* ]] || fail "$*: expected '$want', got '$out'"
}

git init -q "$tmp/my repo" && cd "$tmp/my repo"
echo one > a.txt && git add a.txt && git commit -qm init

echo wip >> a.txt
refuses "uncommitted changes" open r1 1
git checkout -q a.txt
refuses "may only contain" open r1 ../evil

st=$(bash "$S" open r1 1)
refuses "nothing committed" diff r1 1
echo new > "$st/new.txt"
echo two >> "$st/a.txt"
refuses "uncommitted work" diff r1 1
git -C "$st" add -A && git -C "$st" commit -qm work

# the pass sees new and committed files, and only the ticket's, even if the base branch moves
echo other > other.txt && git add other.txt && git commit -qm other
out=$(bash "$S" diff r1 1)
[[ $out == *"+++ b/new.txt"* && $out == *"+two"* ]] || fail "diff misses changes"
[[ $out != *other.txt* ]] || fail "diff leaks the base branch"
sha=$(sed -n '1s/^sha //p' <<< "$out")

# a commit after the approval must not slip in
refuses "is not merged" close r1 1
echo late > "$st/late.txt" && git -C "$st" add -A && git -C "$st" commit -qm late
refuses "back to the pass" merge r1 1 "$sha"
refuses "not a commit sha" merge r1 1 ""
sha=$(bash "$S" diff r1 1 | sed -n '1s/^sha //p')
bash "$S" merge r1 1 "$sha" > /dev/null
[ -f new.txt ] && [ -f late.txt ] || fail "merge brought nothing"

# a leftover station does not block the next run
bash "$S" open r2 1 > /dev/null
bash "$S" close r1 1
[ ! -d "$st" ] || fail "station still there"
[ -z "$(git branch --list 'brigade/r1/*')" ] || fail "branch still there"

echo "station: all checks passed"
