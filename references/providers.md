# Provider adapters

How to launch a cook or a pass on each supported provider. Every adapter has
the same contract:

- **Input:** a single prompt file: the full ticket, or the pass's packet
  (ticket + diff + output of the acceptance commands).
- **Output:** the full text response, saved under `.brigade/runs/<run>/`.
- **Refire context:** noted per adapter. It is what makes "back to the SAME
  cook" work, so save each ticket's session id when it is first fired.

In the commands below, `$RUN` is the **absolute** path of
`.brigade/runs/<run>` in the main checkout, `$STATION` the path printed by
`station.sh open`, `$N` the ticket. Logs written inside a station would count
as uncommitted work.

Only Claude cooks are covered by the plugin's guard: for every other provider the
`protected` patterns must be written in the ticket.

Before launching, verify the provider is actually usable (binary on PATH /
env var set / daemon running). If not, report exactly what's missing and fall
back to the session's native model.

---

## anthropic

**Preferred: native subagent / Task tool.** If the current environment can
spawn subagents, spawn one per ticket with the ticket as the prompt, plus the
station path to work in. A refire continues the same subagent conversation:
context is preserved automatically.

**Fallback: Claude Code CLI.** Headless runs cannot ask for permission: without
the flags below every edit is denied. Allow only the commands the ticket
needs, one `Bash(...)` rule per acceptance command.

```bash
cd "$STATION"   # sessions belong to a folder: resume from the same one
claude -p --model "$COOK_MODEL" --output-format json \
  --permission-mode acceptEdits \
  --allowedTools "Bash(git add:*)" "Bash(git commit:*)" "Bash(npm test:*)" \
  < "$RUN/ticket-$N.md" > "$RUN/ticket-$N.json"
SESSION_ID=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["session_id"])' "$RUN/ticket-$N.json")

# refire: same session, same flags. refire-$N.md starts with "REFIRE:"
claude -p --resume "$SESSION_ID" --model "$COOK_MODEL" --output-format json \
  --permission-mode acceptEdits \
  --allowedTools "Bash(git add:*)" "Bash(git commit:*)" "Bash(npm test:*)" \
  < "$RUN/refire-$N.md" > "$RUN/ticket-$N-refire.json"
```

A non-empty `permission_denials` in the output means the cook was blocked:
fix the allowed commands before counting it as a refire. For the pass, drop
`--permission-mode acceptEdits` and the git rules: it only reads.

Requires: `claude` on PATH, authenticated.

---

## openai (any OpenAI-compatible endpoint)

Works with OpenAI, Azure OpenAI, Groq, Together, LM Studio, etc. — anything
speaking `/v1/chat/completions`.

Env vars: `OPENAI_API_KEY`, optional `OPENAI_BASE_URL` (default
`https://api.openai.com/v1`).

If the OpenAI Codex CLI is installed, prefer it (it's agentic — it can edit
files and run commands itself). **Always pass `--sandbox`**: otherwise the
user's own Codex config decides, and it may allow full disk access. Cooks get
`workspace-write`, the pass gets `read-only`.

```bash
codex exec --model "$COOK_MODEL" --sandbox workspace-write -C "$STATION" \
  --json -o "$RUN/ticket-$N.md" - < "$RUN/ticket-$N-prompt.md" > "$RUN/ticket-$N.jsonl"
THREAD_ID=$(sed -n 's/.*"thread_id":"\([^"]*\)".*/\1/p' "$RUN/ticket-$N.jsonl" | head -1)

# refire: by id, never --last (with parallel cooks it picks someone else's
# session). --sandbox and -C go before "resume", which does not accept them.
codex exec --sandbox workspace-write -C "$STATION" \
  resume "$THREAD_ID" --json -o "$RUN/ticket-$N-refire.md" - < "$RUN/refire-$N.md" > "$RUN/ticket-$N-refire.jsonl"
```

The sandbox blocks commits from a station (its git data lives in the main
checkout). Tell the cook not to commit, then commit for them after checking
that `git status` lists only files in the ticket's scope:

```bash
git -C "$STATION" add -- <files in scope> && git -C "$STATION" commit -m "ticket $N: <title>"
```

Otherwise use the raw chat API. Note the crucial difference: a bare chat model
**cannot touch the filesystem**. In that mode the cook returns unified diffs,
and the chef applies them at the station and commits as above:

```bash
MODEL="$COOK_MODEL" python3 - "$RUN/ticket-$N.md" <<'PY' > "$RUN/ticket-$N-request.json"
import json, os, pathlib, sys
print(json.dumps({
  "model": os.environ["MODEL"],
  "messages": [
    {"role": "system", "content":
     "You are a Brigade cook. Return your changes as unified diffs in "
     "```diff blocks, plus the exact commands to verify them. Nothing else."},
    {"role": "user", "content": pathlib.Path(sys.argv[1]).read_text()}
  ]
}))
PY
curl -s "${OPENAI_BASE_URL:-https://api.openai.com/v1}/chat/completions" \
  -H "Authorization: Bearer $OPENAI_API_KEY" \
  -H "Content-Type: application/json" \
  -d @"$RUN/ticket-$N-request.json"
```

Refires: replay the full message history (ticket → assistant reply → the
pass's notes) — the API is stateless, so *you* are the context preservation.
Apply returned diffs with `git apply --check` first; if a diff doesn't apply,
that's an automatic refire with the apply error included.

---

## ollama (local)

Env: daemon at `OLLAMA_HOST` (default `http://localhost:11434`). Check with
`curl -s $OLLAMA_HOST/api/tags`.

```bash
ollama run "$COOK_MODEL" < "$RUN/ticket-$N.md" > "$RUN/ticket-$N-out.md"
```

Or the chat API (needed for refires, same stateless replay as openai):

```bash
curl -s "$OLLAMA_HOST/api/chat" -d '{
  "model": "qwen2.5-coder:14b",
  "stream": false,
  "messages": [...]
}'
```

Same limitation as raw openai chat: diff-mode output, the chef applies and commits. Local
models are weaker — prefer them for small, well-scoped tickets and for the
pass (judging a diff against explicit criteria is easier than
writing code). Consider lowering `max_parallel_cooks` to 2 to avoid saturating
local hardware.

---

## Mixing providers

The config sets one provider per role, but a ticket may override it:
add `provider: ollama` / `model: ...` lines to its front matter when it is trivial enough for a cheap local model. The pass's provider
never has to match the cook's — a fresh-palate pass on a *different*
provider is actually a feature (uncorrelated blind spots).
