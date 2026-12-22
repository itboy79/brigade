#!/usr/bin/env bash
# station.sh — one git worktree per ticket, from open to close.
#
#   station.sh open  <run> <ticket> [cook-model] [title]
#                                          create the station from HEAD, print its path
#   station.sh diff  <run> <ticket> [sha]  print sha, risk, rules and the diff for the pass;
#                                          with [sha], only what changed since that verdict
#   station.sh verdict <run> <ticket> <APPROVE|REFIRE|86D> <sha>
#                                          log what the pass decided
#   station.sh merge <run> <ticket> <sha>  merge into the current branch, only if <sha> is still the tip
#   station.sh close <run> <ticket>        remove the station and its merged branch
#
# Every step is appended to .brigade/runs/log.csv, which the pane reads.
# Run it from the main checkout. Any refusal exits 1 with the reason on stderr.
set -euo pipefail

die() { echo "station: $*" >&2; exit 1; }
usage() { sed -n '4,11s/^# *//p' "$0" >&2; exit 2; }

[ $# -ge 3 ] || usage
cmd=$1 run=$2 ticket=$3
[[ $run =~ ^[A-Za-z0-9_-]+$ && $ticket =~ ^[A-Za-z0-9_-]+$ ]] ||
  die "run and ticket may only contain letters, digits, - and _"

root=$(git rev-parse --show-toplevel)
branch="brigade/$run/$ticket"
station="$(dirname "$root")/$(basename "$root")-station-$run-$ticket"

# record <event> [sha] [risk] [model] [title]: one line, never a reason to fail
# (a pass in a read-only sandbox can still run diff).
record() {
  local dir="$root/.brigade/runs" f=() v
  for v in "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$run" "$ticket" "$1" "${2:-}" "${3:-}" "${4:-}" "${5:-}"; do
    f+=("$(printf %s "$v" | tr ',"\r\n' '    ')")
  done
  {
    mkdir -p "$dir"
    [ -e "$dir/.gitignore" ] || echo '*' > "$dir/.gitignore"
    [ -e "$dir/log.csv" ] || echo time,run,ticket,event,sha,risk,model,title > "$dir/log.csv"
    (IFS=,; echo "${f[*]}") >> "$dir/log.csv"
  } 2> /dev/null || true
}
require_station() { [ -d "$station" ] || die "no station at $station"; }
require_clean() {
  local dirty
  dirty=$(git -C "$station" status --porcelain)
  [ -z "$dirty" ] || die "uncommitted work in $station:
$dirty"
}

case $cmd in
  open)
    [ -z "$(git -C "$root" status --porcelain --untracked-files=no)" ] ||
      die "the checkout has uncommitted changes: cooks would not see them"
    base=$(git -C "$root" rev-parse HEAD)
    git -C "$root" worktree add -q -b "$branch" "$station" "$base" >&2
    git -C "$root" config "branch.$branch.brigadeBase" "$base"
    record open "$base" "" "${4:-}" "${5:-}"
    echo "$station"
    ;;
  diff)
    require_station
    require_clean
    base=$(git -C "$root" config "branch.$branch.brigadeBase") || die "no recorded base for $branch"
    sha=$(git -C "$station" rev-parse HEAD)
    ! git -C "$station" diff --quiet "$base" "$sha" || die "nothing committed in $station"
    from=$base
    if [ $# -ge 4 ]; then
      from=$(git -C "$station" rev-parse --verify -q "$4^{commit}") || die "'$4' is not a commit"
      git -C "$station" merge-base --is-ancestor "$from" "$sha" || die "$4 is not part of $branch"
      ! git -C "$station" diff --quiet "$from" "$sha" || die "nothing changed since $4"
    fi
    # Risk and protected paths always come from the whole ticket, renames included.
    house=$(git -C "$station" -c core.quotePath=false diff --name-only --no-renames "$base" "$sha" |
      python3 "$(dirname "$0")/house.py" paths) || die "the ticket cannot go to the pass"
    risk=${house%%$'\n'*} risk=${risk#risk } risk=${risk%%:*}
    record pass "$sha" "$risk"
    echo "sha $sha"
    echo "$house"
    git -C "$station" --no-pager diff --no-ext-diff --no-color "$from" "$sha"
    ;;
  verdict)
    [ $# -eq 5 ] || usage
    [[ $4 =~ ^(APPROVE|REFIRE|86D)$ ]] || die "the verdict is APPROVE, REFIRE or 86D, not '$4'"
    sha=$(git -C "$root" rev-parse --verify -q "$5^{commit}") || die "'$5' is not a commit"
    record "$4" "$sha"
    ;;
  merge)
    [ $# -eq 4 ] || usage
    [[ $4 =~ ^[0-9a-f]{7,40}$ ]] || die "'$4' is not a commit sha"
    require_station
    require_clean
    tip=$(git -C "$root" rev-parse "refs/heads/$branch")
    [ "$(git -C "$station" rev-parse HEAD)" = "$tip" ] || die "$station is not on $branch"
    [[ $tip == "$4"* ]] || die "approved $4 but $branch is now at $tip: back to the pass"
    git -C "$root" merge --no-ff -m "brigade: merge ticket $ticket ($run)" "$branch"
    record merged "$tip"
    ;;
  close)
    require_station
    git -C "$root" merge-base --is-ancestor "$branch" HEAD || die "$branch is not merged"
    git -C "$root" worktree remove "$station"
    git -C "$root" branch -q -D "$branch" # merged into HEAD: checked above
    ;;
  *) usage ;;
esac
