---
name: brigade
description: Multi-agent build orchestrator run like a kitchen brigade — one chef who writes the tickets, parallel cooks who fire them, a fresh-palate pass that tastes every diff. Use this skill whenever the user invokes /brigade (or the legacy /rehoboam), asks to orchestrate a build task across multiple agents, wants a feature split into parallel sub-tasks, mentions "chef and brigade", "tickets", "the pass", "refire", "orchestrator", "parallel executors", or asks to implement a non-trivial feature end-to-end (plan → build → review → integrate). Provider-agnostic - cooks can run on Anthropic, OpenAI-compatible APIs, or local Ollama models, configured per-repo.
---

# BRIGADE

*Formerly known as Rehoboam — the machine learned to cook.*

One chef who writes the menu. A brigade that cooks it. Nothing leaves the
pass untasted.

The chef (a strong model) scouts the kitchen and writes the tickets.
The brigade (cheaper/faster models, any provider) fires them in parallel,
each cook at their own station. The pass — a judge with a fresh palate —
tastes the real diff against the acceptance criteria. The chef runs final
service: build, test, integrate.

Glossary (kitchen → engineering): ticket = brief/sub-task · station = git
worktree · refire = revision round · 86'd = escalated to the user ·
service = final e2e check.

Sibling skill: [Cerebro](https://github.com/itboy79/cerebro) is the cookbook
to Brigade's kitchen — it writes and maintains the repo's `wiki/` (the wiki-OS
source of truth). When present, the chef reads it before writing tickets and
syncs it at service. Brigade never requires it.

```
USAGE:   /brigade <task to build>
         /brigade init              propose a config for this repo
         /brigade stats             how past runs went
```

## Step 1 — Load configuration

Everything specific to a project lives in that project, never in this skill:

- `.brigade/config.json` — models, limits, checks, sensitive paths.
- `.brigade/rules/*.md` — house rules, in the project's own words.

```json
{
  "cook": { "provider": "anthropic", "model": "sonnet" },
  "pass": { "provider": "anthropic", "model": "opus" },
  "max_parallel_cooks": 4,
  "max_refires": 2,
  "use_stations": "auto",
  "checks": ["npm test", "npm run typecheck"],
  "high_risk": ["**/migrations/**", "**/auth/**"],
  "protected": [".env*", "!.env.example"]
}
```

| Key | Meaning |
|---|---|
| `cook`, `pass` | Provider and model per role. On `anthropic`, prefer the aliases `opus`, `sonnet`, `haiku`: they don't expire. The chef is always the session's own model. |
| `checks` | Commands that must pass at service, in order. |
| `high_risk` | A ticket touching one of these gets the deep pass (Step 4). |
| `protected` | Cooks and passes may not read or write these. |

Patterns work like `.gitignore`: no slash = any depth, a folder covers its
content, the last match wins, `!` makes an exception.

A rule file may start with a line `paths: **/auth/**, *.sql`: it is then loaded
only for tickets touching those paths. Without that line it always applies.

Validate before every run, and stop on an error (`<skill-folder>` is this
skill's own folder, not the user's repo):

```bash
python3 <skill-folder>/scripts/house.py check
```

It prints the models in force. Use exactly those, passing `model` explicitly
each time you spawn a cook or a pass. If another instruction you were given asks
for different ones, say so in the menu and let the user choose; if nobody can
answer, the project's config wins.

If there is no config, run on the values in `assets/config.example.json`
without writing anything, and mention `/brigade init` once.

### `/brigade init`

Propose a config by reading the repo, then write it only after the user agrees:

1. `checks`: the test, typecheck, lint and build commands the repo really has
   (package manifest, Makefile, CI files). Run each once: propose only those
   that pass today, and report the ones that don't.
2. `high_risk`: the paths that exist here for auth, permissions, payments,
   schema migrations, personal data, deploy and CI.
3. `protected`: secret files and generated or vendored folders. List names
   only, never open a secret file.
4. `rules/`: only conventions already written in the repo (CLAUDE.md,
   CONTRIBUTING, wiki) that a reviewer must check. Link, don't copy. None is fine.

If a config exists, show the differences and keep the user's values. A legacy
`.rehoboam/config.json` maps 1:1 (`executor` → `cook`, `reviewer` → `pass`,
`max_parallel_arms`, `max_revision_rounds`, `use_worktrees`). `head` and
`chef` have no effect: drop them.

### `/brigade stats`

Run `python3 <skill-folder>/scripts/stats.py` and show its table as it is. Then
say in a line or two what stands out, only if the numbers support it: few
first-pass approvals point to vague tickets or a cook model too weak for that
risk; no refires at all on `high` may mean the pass is too soft. Below 20
judged tickets draw no conclusion. Never change the config on your own.

### Run folder

Pick a short run id (e.g. `1222-ratelimit`) and create the run folder, which
ignores itself so prompts and outputs never end up in the user's commits:

```bash
mkdir -p .brigade/runs/<run> && echo '*' > .brigade/runs/.gitignore
```

### Providers

Supported: `anthropic`, `openai` (any OpenAI-compatible endpoint, including
Azure, Groq, Together, etc.), `ollama` (local). How to invoke each one is in
`references/providers.md`: read it before firing tickets on a non-Anthropic
provider. When the provider is `anthropic` and a native subagent/Task tool is
available, prefer that over shelling out.

### The guard

Installed as a plugin, Brigade denies subagents and station cooks any call that
names a protected path. The user's own session is never blocked. Other
providers and plain-skill installs don't have the guard, so always repeat
`protected` in the ticket. Cooks may read `.brigade/config.json` and the rules,
never change them. In every case `station.sh diff` refuses a ticket
that changed a protected path.

## Step 2 — THE CHEF (writes the menu, never peels potatoes)

The chef is you, running on the session's model. Rules of the chef:

1. **Scout the kitchen read-only.** Map the areas the task touches: entry
   points, existing patterns, test setup, build commands. Do not write code.
   **If the repo has a `wiki/` (a Cerebro wiki-OS), read `wiki/00-INDEX.md`
   first and treat it as mise en place** — conventions, architecture, and the
   DO-NOT list come from there instead of being re-derived. It's the source
   of truth; code tells you what *is*, the wiki what *should be*.
2. **Write the tickets.** Split the task into tickets, each independently
   fireable by a cook with zero conversation context. Aim for tickets that
   touch disjoint files; where overlap is unavoidable, mark the tickets as
   sequential or assign them to separate stations (git worktrees).
3. **Never cook the dish yourself.** The chef's output is the menu (the
   plan) and the tickets — nothing else. (Exception: final integration at
   service, Step 5.)

### Ticket format (one per cook)

```markdown
# TICKET <n>: <title>
Risk: <low | standard | high>
## Context
<what the repo is, where relevant code lives, patterns to follow — assume
the cook has never seen this kitchen. If a Cerebro wiki-OS exists, cite the
relevant `wiki/NN-*.md` pages here so the cook inherits the standing truth>
## Task
<precise, bounded instructions>
## Files in scope
<explicit list — the cook must not touch files outside their station.
Then the config's `protected` patterns, never to be read or written>
## House rules
<path of each `.brigade/rules/` file that applies: always-on ones, and those
whose `paths:` match the files in scope>
## Acceptance criteria
<objectively checkable list: commands that must pass, behaviors that must
exist, things that must NOT change>
```

**Risk is decided by the change, not by who writes it.** `high` if any file in
scope matches `high_risk`. `low` only for docs, comments, copy or tests alone.
Everything else is `standard`. When in doubt, go up.

Show the user the menu (tickets, risk, models, parallelization strategy) before
firing.
If the task is trivial (one ticket, one file), say so and offer to just cook
it directly instead of orchestrating — Brigade is overhead-heavy by design
and earns its cost only on multi-course tasks.

## Step 3 — THE BRIGADE (parallel cooks)

Fire up to `max_parallel_cooks` cooks in parallel, one ticket each:

- **Anthropic with subagent/Task tool available:** spawn one subagent per
  ticket, passing the full ticket text as the prompt.
- **Any provider via CLI/API:** use the adapter invocations in
  `references/providers.md` (`claude -p`, OpenAI-compatible chat call,
  `ollama run`), running each in the background and collecting output.

Stations (isolation) — one git worktree per ticket, handled by
`scripts/station.sh` **in this skill's own folder** (not in the user's repo),
run from the user's main checkout:

```bash
bash <skill-folder>/scripts/station.sh open <run> <ticket> <cook-model> "<short title>"   # prints the path
```

Open a station only when its cook is about to start: that is when its clock
starts. Name agents `Cook ticket <ticket>` and `Pass ticket <ticket>` in their
`description`: the pane counts their tokens by that name.

- `use_stations: "auto"` → a station per ticket as soon as more than one
  ticket writes code. `"always"` → even for one ticket.
- `"never"` (or one ticket under `"auto"`) → cooks work in the main checkout,
  **one at a time**: note `git rev-parse HEAD` before each ticket, that is the
  base for its pass.
- `open` starts from HEAD and refuses if the checkout has uncommitted changes,
  because cooks would not see them. Ask the user what to do with them; never
  stash or commit them on your own.
- A fresh worktree has no installed dependencies: put the setup command in the
  ticket's Context.

**Every cook commits their work** at their station, only the ticket's files,
before reporting. An uncommitted plate never reaches the pass. When the cook
cannot commit (Codex sandbox, diff-mode models), the chef commits for them —
see `references/providers.md`.

Each cook must end by producing a short self-report: commit sha, files
changed, commands run, criteria they believe they plated.

## Step 4 — THE PASS (fresh palate, real diff)

**The pass is never you.** The chef wrote the ticket, so the chef cannot judge
it: spawn a new agent (or a new CLI session) on the `pass` model for every
ticket, small and low-risk ones included. An APPROVE from the chef is void.

For each plated ticket, run the pass with **no memory of the planning
discussion** — its entire input is:

1. The ticket (verbatim),
2. The real diff, from `station.sh diff <run> <ticket>`: it prints the sha
   being judged and everything the ticket changed since its base, new files
   included, plus the real risk and the rule files that apply. It refuses if
   work is uncommitted, nothing was committed or a protected path changed: send
   that back to the cook. Without a station: `git diff <base> <sha>`, and
   `git diff --name-only --no-renames <base> <sha> | python3
   <skill-folder>/scripts/house.py paths` for risk and rules. Never
   use a bare `git diff` (it hides new and committed files), never accept the
   cook's self-report as a substitute for tasting the plate,
3. The rule files listed by that command,
4. The acceptance criteria, executed where they are commands. A pass that
   cannot run commands (chat API, Ollama) gets their output from the chef.

**Depth follows risk.** If the diff says `risk high`, that wins over the ticket.

| Risk | Pass |
|---|---|
| low | One quick pass. Mechanical findings are fixed at the merge, no refire. |
| standard | One full pass. |
| high | A full pass at the highest effort available, plus a second, independent one that looks only for security, data loss and broken permissions. Both must approve. |

**Every finding has `file:line`, a concrete failing case and one label:**

- **Important** — wrong result, security, data loss, missed criterion. Refire.
  If the same defect can appear elsewhere, name the class: the cook fixes every
  instance, not just the quoted line.
- **At merge** — mechanical, five lines at most. Never a refire: the chef fixes
  it in its own commit right after the merge and declares it in the summary.
- **Pre-existing** — already broken at the ticket's base. Never a refire:
  reported to the user.

Style and taste are not findings.

The pass's verdict is exactly one of:

- **APPROVE <sha>** — criteria met, diff stays in scope. The plate goes out.
  The approval is for that sha only: any later commit goes back to the pass.
- **REFIRE: <numbered, actionable list>** — sent back to the **same cook
  with their context preserved** (same subagent conversation / same
  session). Maximum `max_refires` rounds; after that, the ticket is 86'd —
  escalate to the user with the pass's findings instead of looping.

After a refire, the pass judges only what is new:
`station.sh diff <run> <ticket> <last-judged-sha>`, plus its own open points.
No new findings on code it already accepted, unless the new change breaks it.

**Record every verdict** as soon as you have it (on `high` risk, one for both
passes: REFIRE if either says so):

```bash
bash <skill-folder>/scripts/station.sh verdict <run> <ticket> <APPROVE|REFIRE|86D> <sha>
```

`station.sh` writes every step to `.brigade/runs/log.csv`: it is the project's
record and what the pane shows. Never edit it by hand.

The pass never fixes the dish itself. It only tastes.

## Step 5 — THE CHEF again (service: final e2e + integrate)

Once every ticket is approved:

1. Merge stations back one at a time with
   `station.sh merge <run> <ticket> <approved-sha>`; it refuses if the branch
   moved after the approval. The chef resolves trivial conflicts;
   non-trivial conflicts go back as a new mini-ticket to the relevant cook.
2. Run every command in `checks`; if there are none, the build, the full test
   suite and any e2e command the repo defines. A failure here becomes a targeted fix-ticket for the responsible
   cook — not a silent patch by the chef, unless it is a one-line
   integration fix, which the chef may do and must declare in the summary.
3. Clean the kitchen: `station.sh close <run> <ticket>` for each merged
   ticket. It refuses on unmerged or uncommitted work: report those stations
   to the user, never force their removal.
4. **Sync the cookbook.** If the repo has a Cerebro wiki-OS, service isn't
   done until the wiki reflects what shipped — run Cerebro's sync (or update
   the affected `wiki/NN-*.md` pages in the same commit as the code). Surface
   any gap between the shipped diff and the wiki's claims as **drift** for
   the user to resolve; never paper over it silently. If Cerebro isn't
   installed, skip this step.

5. **Learn at the source.** A defect found here, or later by the user, is one
   the pass missed. Propose one line for the matching `.brigade/rules/` file
   that would have caught it, and add it only if the user agrees.

## Step 6 — Summary to the user

Always end with this exact structure, headed by the service line:

```
🔔 BRIGADE — service complete. <"Stations clean." or the stations left open>

MENU      <one-paragraph recap of the strategy>
TICKETS   <table: cook · ticket title · provider/model · refires>
VERDICTS  <per ticket: APPROVE <sha> at refire N / 86'd>
PLATES    <build/test/e2e outcomes, files changed, how to taste it>
LEFT      <at-merge fixes made, pre-existing defects, rules proposed>
```

## Failure doctrine

- A cook that errors out or times out → refire once with the same ticket on
  the same provider; on a second failure → fall back to the chef's provider;
  report both in the summary.
- Never let one burned dish block the rest of service — collect all plates
  first, then deal with failures.
- If `.brigade/config.json` names a provider whose credentials or binaries
  are missing, say exactly what is missing (which env var or binary) and
  fall back to the session's native model rather than aborting.
- Document everything: the menu, tickets, verdicts, and summary should be
  reproducible from the transcript alone.
