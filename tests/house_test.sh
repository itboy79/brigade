#!/usr/bin/env bash
# House rules on a throwaway repo:  bash tests/house_test.sh
set -euo pipefail

D="$(cd "$(dirname "$0")/.." && pwd)/scripts"
tmp=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$tmp"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t

fail() { echo "FAIL: $*" >&2; exit 1; }
event() { # event <agent id> <cwd> <tool> <input key> <value>
  python3 -c 'import json,sys; a,c,t,k,v=sys.argv[1:]; print(json.dumps({"agent_id":a,"cwd":c,"tool_name":t,"tool_input":{k:v}}))' "$@"
}
denied()  { event "$@" | python3 "$D/house.py" guard 2>/dev/null && fail "guard let through: $*" || [ $? -eq 2 ] || fail "wrong exit: $*"; }
allowed() { event "$@" | python3 "$D/house.py" guard || fail "guard blocked: $*"; }

repo="$tmp/my repo"
git init -q "$repo" && cd "$repo"
mkdir -p .brigade/rules src/auth
echo code > src/auth/login.js; echo code > src/a.js; echo s > .env
git add src && git commit -qm init

allowed a1 "$repo" Read file_path "$repo/.env"   # no config, no guard

cat > .brigade/config.json <<'J'
{ "cook": {"provider": "anthropic", "model": "sonnet"},
  "protected": [".env*", "!.env.example", "infra/**/prod/", "/root.txt"], "high_risk": ["**/auth/**"], "checks": ["true"] }
J
printf 'paths: **/auth/**, *.sql\n# Auth\n' > .brigade/rules/auth.md
printf '# Always\n' > .brigade/rules/style.md
python3 "$D/house.py" check > /dev/null

denied  a1 "$repo" Read file_path "$repo/.env"
denied  a1 "$repo" Read file_path "$repo/apps/web/.env.local"
denied  a1 "$repo" Read file_path .ENV
denied  a1 "$repo" Bash command "cd src && cat ../.env|head"
denied  a1 "$repo/src" Bash command "cat ../.env"
denied  a1 "$repo" Bash command "x=\$(<.env)"
denied  a1 "$repo" Write file_path "$repo/infra/eu/prod/main.tf"
denied  a1 "$repo" Write file_path "$repo/root.txt"
denied  a1 "$repo" Edit file_path "$repo/.brigade/config.json"
denied  a1 "$repo" Read file_path "$tmp/elsewhere/.env"
allowed a1 "$repo" Read file_path "$repo/.brigade/config.json"
allowed a1 "$repo" Read file_path "$repo/.env.example"
allowed a1 "$repo" Read file_path "$repo/src/root.txt"
allowed a1 "$repo" Bash command "npm test -- src/environment.js"
allowed ""  "$repo" Read file_path "$repo/.env"   # the user's own session
ln -s "$repo/.env" src/link
denied  a1 "$repo" Read file_path "$repo/src/link"
rm src/link

# a headless cook has no agent id: its station gives it away
st=$(bash "$D/station.sh" open r1 1)
denied "" "$st" Read file_path "$st/.env"
denied "" "$st" Read file_path "$repo/.env"

# diff reports risk and rules for the whole ticket, content only since the last verdict
echo two >> "$st/src/auth/login.js" && git -C "$st" commit -qam one
first=$(git -C "$st" rev-parse HEAD)
echo two >> "$st/src/a.js" && git -C "$st" commit -qam two
out=$(bash "$D/station.sh" diff r1 1 "$first")
[[ $out == *"risk high: src/auth/login.js"* && $out == *rules/auth.md* && $out == *rules/style.md* ]] || fail "risk or rules missing: $out"
[[ $out == *"b/src/a.js"* && $out != *"b/src/auth/login.js"* ]] || fail "re-pass shows old changes"
st2=$(bash "$D/station.sh" open r1 2)
echo x >> "$st2/src/a.js" && git -C "$st2" commit -qam x
out=$(bash "$D/station.sh" diff r1 2)
[[ $out == *"risk standard"* && $out != *rules/auth.md* ]] || fail "rule loaded for nothing: $out"

# whatever the guard missed, the diff refuses
echo s > "$st2/.env" && git -C "$st2" add -f .env && git -C "$st2" commit -qm oops
if out=$(bash "$D/station.sh" diff r1 2 2>&1); then fail "protected file reached the pass"; fi
[[ $out == *"protected paths changed: .env"* ]] || fail "unclear refusal: $out"

# a config the run would refuse still leaves agents alone, and still protects
for old in '{"use_stations": "git-worktree-stations", "protected": [".env*"]}' \
           '{"pass": {"reviews": "real-diff"}, "refire_max": 2, "protected": [".env*"]}'; do
  echo "$old" > .brigade/config.json
  if python3 "$D/house.py" check > /dev/null 2>&1; then fail "accepted config: $old"; fi
  allowed a1 "$repo" Bash command "git status"
  allowed a1 "$repo" Edit file_path "$repo/src/a.js"
  denied  a1 "$repo" Read file_path "$repo/.env"
done

# an unreadable config blocks cooks, not the user
for bad in '{' '[]' '{"protected": ".env"}' '{"max_refires": -1}' '{"cook": {"provider": "x", "model": "y"}}'; do
  echo "$bad" > .brigade/config.json
  if python3 "$D/house.py" check > /dev/null 2>&1; then fail "accepted config: $bad"; fi
done
echo '{' > .brigade/config.json
denied  a1 "$repo" Read file_path "$repo/src/a.js"
allowed "" "$repo" Read file_path "$repo/src/a.js"

echo "house: all checks passed"
