<p align="center">
  <img src="docs/banner.svg" alt="BRIGADE — the kitchen pass" width="880"/>
</p>

<p align="center">
  <a href="LICENSE"><img alt="License: MIT" src="https://img.shields.io/badge/license-MIT-8d5a2b.svg"></a>
  <img alt="Python" src="https://img.shields.io/badge/python-3.9%2B-e8b45a.svg">
  <img alt="Claude Code Skill" src="https://img.shields.io/badge/claude--code-skill-f3efe7.svg">
  <img alt="Providers" src="https://img.shields.io/badge/providers-anthropic%20%7C%20openai%20%7C%20ollama-6b6154.svg">
  <a href="https://github.com/itboy79/cerebro"><img alt="sibling of Cerebro" src="https://img.shields.io/badge/sibling%20of-Cerebro-8F5BFF.svg"></a>
</p>

# Brigade

*Formerly known as Rehoboam — the machine learned to cook.*

A multi-agent build orchestrator run like a professional kitchen, packaged
as a [Claude Code skill](https://docs.claude.com/en/docs/claude-code/skills).

**One chef writes the menu. A brigade cooks it. Nothing leaves the pass
untasted.**

> *A chef is essential in the kitchen. But putting him on dish duty or
> peeling potatoes is a waste — of talent, and of budget. Brigade runs your
> codebase the way Escoffier ran a kitchen in 1903: specialized roles,
> parallel stations, and a pass where every plate gets tasted before it
> goes out. Multi-agent orchestration, a century early.*
>
> — the Crypto Chef 👨‍🍳

- 👨‍🍳 **The Chef** — *the head.* A strong model that scouts the kitchen,
  writes the tickets, and **never peels the potatoes**: it doesn't write the
  implementation itself.
- 🔥 **The Brigade** — *the arms.* Parallel cooks (cheaper/faster models,
  **any provider**: Anthropic, OpenAI-compatible, Ollama), each firing one
  ticket at their own station (git worktree) as soon as there is more than one.
- 👅 **The Pass** — *the reviewer.* A fresh-palate judge that tastes the
  *real diff* and executes the acceptance criteria. Approves, or sends the
  dish back to the *same* cook (context preserved) for up to 2 refires.
- 🔔 **Service** — the chef's final end-to-end check: build, test,
  integrate, clean the kitchen.

```
USAGE:   /brigade <task to build>
         /brigade init
         /brigade stats

you ─── /brigade "add rate limiting to the API"
 │
 ▼
┌──────────────────────────────────────────────────┐
│ 👨‍🍳 THE CHEF — executive chef (strong model)      │
│ scouts the kitchen · writes the tickets          │
│ never peels the potatoes                         │
└──────────────────────────────────────────────────┘
   │ ticket #1       │ ticket #2       │ ticket #n
   ▼                 ▼                 ▼
┌──────────┐    ┌──────────┐    ┌──────────┐    THE BRIGADE
│   cook   │    │   cook   │    │   cook   │    fires in parallel,
│   (any   │    │   (any   │    │   (any   │    stations (worktrees)
│ provider)│    │ provider)│    │ provider)│    if needed
└──────────┘    └──────────┘    └──────────┘
   │                 │                 │
   ▼                 ▼                 ▼
┌──────────────────────────────────────────────────┐
│ 👅 THE PASS (fresh palate)                       │
│ tastes the real diff · runs acceptance criteria  │
└──────────────────────────────────────────────────┘
   │ approve                    │ refire (max 2)
   ▼                            └─▶ back to the SAME cook,
┌────────────────────────────┐      context preserved
│ 👨‍🍳 CHEF — SERVICE          │
│ build · test · integrate   │
└────────────────────────────┘
   │
   ▼
🔔 summary: menu · tickets · verdicts · plates
```

## Why

Big tasks fail in single-agent runs for two boring reasons: the context
window fills up with implementation noise, and the model grades its own
homework. It's the one-man kitchen problem — the same person invents the
menu, cooks every course, *and* reviews the restaurant. Brigade splits the
roles apart: planning and cooking happen in different contexts, and tasting
happens in a context that has seen *nothing* except the ticket and the diff.
The pass can't be charmed by the cook's story about the dish, because it
never hears it — it only tastes the plate.

There's a cost angle too: paying frontier-model prices to have your
strongest model grep through boilerplate is paying the executive chef to
wash dishes. With Brigade the chef thinks once, briefly, at chef prices —
and the volume work runs on brigade-priced models.

## Glossary

| Kitchen | Engineering |
| ------------- | ----------------------------------------- |
| Menu          | The plan                                  |
| Ticket        | A self-contained brief / sub-task         |
| Cook          | A parallel executor agent                 |
| Station       | A git worktree (isolation)                |
| The pass      | The fresh-context reviewer                |
| Refire        | A revision round (max 2, same cook)       |
| 86'd          | Escalated to the user                     |
| Service       | The final end-to-end check + integration  |

## Brigade & Cerebro — the kitchen and its cookbook

Brigade has a sibling: **[Cerebro](https://github.com/itboy79/cerebro)**,
a model-agnostic skill that scans your whole repo and writes a Karpathy-style
**wiki-OS** — numbered, LLM-first markdown pages that become the project's
single source of truth. Where Brigade is the *kitchen*, Cerebro is the
*cookbook*: the standing reference every cook is expected to know before
service.

They compose in both directions, and neither requires the other:

- **Cerebro → Brigade.** On a big job, Cerebro's scan can delegate per-module
  chunks to Brigade's cooks and review their drafts before committing a page
  — the brigade does the prep, one mind writes the recipes.
- **Brigade → Cerebro.** When a repo has a `wiki/`, the chef reads it as
  *mise en place* before writing tickets (conventions, architecture, the
  DO-NOT list come free), each ticket cites the wiki pages in scope, and
  **service isn't done until the wiki is synced** — Cerebro's Second Law
  (*no task ends without a sync*) becomes part of closing the kitchen. Any
  gap between what a cook shipped and what the wiki claims surfaces as
  **drift**, never a silent patch.

If Cerebro is installed in the repo, Brigade uses it automatically for both
the pre-service read and the post-service sync. If it isn't, Brigade runs
exactly as before — the pairing is a force multiplier, never a dependency.

## Install

As a plugin, from a terminal:

```bash
claude plugin marketplace add itboy79/brigade
claude plugin install brigade@brigade
```

Or as a plain skill, available in every project (update with `git pull`):

```bash
git clone https://github.com/itboy79/brigade.git ~/.claude/skills/brigade
```

Pick one: with both, the skill is listed twice.

Then in Claude Code:

```
/brigade add rate limiting to the API
```

The skill also triggers on natural phrasing — "orchestrate this across
agents", "split this feature into parallel sub-tasks" — and still answers
to the legacy `/rehoboam`.

## Configuration

Nothing about your project lives in the skill. Run this once per repo:

```
/brigade init
```

It reads the repo and proposes a `.brigade/config.json`; nothing is written
until you agree. Without a config, Brigade runs on
[the defaults](assets/config.example.json).

```jsonc
{
  "cook": { "provider": "anthropic", "model": "sonnet" },
  "pass": { "provider": "anthropic", "model": "opus" },
  "max_parallel_cooks": 4,
  "max_refires": 2,
  "use_stations": "auto",                              // auto | always | never
  "checks": ["npm test", "npm run typecheck"],         // must pass at service
  "high_risk": ["**/migrations/**", "**/auth/**"],     // two passes, max effort
  "protected": [".env*", "!.env.example"]              // off limits to cooks
}
```

The chef is always the model of your session. Any other role can run on any
provider, and mixing them is encouraged: a pass on a *different* provider than
the cooks has an uncorrelated palate.

**House rules** go in `.brigade/rules/*.md`. Start a file with
`paths: **/auth/**, *.sql` to load it only when a ticket touches those paths:

```markdown
paths: **/migrations/**
Every migration has a rollback. No column is dropped in the same release that
stops using it.
```

**Protected paths** are enforced twice. The plugin denies Claude subagents and
station cooks any call that names one (your own session is never blocked), and
`station.sh diff` refuses a ticket that changed one, whatever the provider. It
stops slips, not a determined attacker: it is not a sandbox. Installed as a
plain skill, only the second check applies.

Upgrading from 1.x: most configs keep working. If a run refuses an old value,
`/brigade init` proposes the fix; until then the guard still works. `chef` never had any effect
and is now ignored.

### Providers

| Provider    | How cooks fire                                             | Refire context        |
| ----------- | ---------------------------------------------------------- | --------------------- |
| `anthropic` | Native subagents, or `claude -p` (agentic: edits files)     | Session resume        |
| `openai`    | Codex CLI if present (agentic), else chat API in diff-mode  | Stateless replay      |
| `ollama`    | Local chat API in diff-mode                                 | Stateless replay      |

*Diff-mode:* a bare chat model can't touch the filesystem, so it returns
unified diffs and the chef applies them (`git apply --check` first — a diff
that doesn't apply is an automatic refire). Full adapter details, including
`OPENAI_BASE_URL` for Azure/Groq/Together/LM Studio, are in
[`references/providers.md`](references/providers.md).

## Watching a run

Installed as a plugin, Brigade opens a pane beside the chat when the first
station opens: one row per ticket, with status, model, risk, refires, time and
tokens. A line above the prompt sums it up (`2 cooking · 1 at the pass`), and a
notice appears when a ticket needs you or the service is complete.

```
/brigade-pane
```

reopens it. It reads `.brigade/runs/log.csv`, which `station.sh` writes at every
step, so it follows cooks on any provider; tokens are counted only for Claude
subagents. Tickets cooked without a station show up only at their verdict.

## How it is going

```
/brigade stats
```

reads the same log and tells how many tickets the pass approved at first taste,
refires per ticket, how many were 86'd and the median time from station to
merge, by risk and by cook model:

```
                          judged  first pass   refires    86d    time
all                            2         50%      0.50      0      2m
risk high                      1          0%      1.00      0      2m
risk standard                  1        100%      0.00      0      2m
model haiku                    2         50%      0.50      0      2m
```

The log stays on your machine: `.brigade/runs/` is never committed.

## The intro

Steam over the toque, tickets printing on the rail, and the service bell (pure
Python ANSI, zero dependencies). Claude Code captures command output, so it
cannot play during a run: start it yourself in a terminal.

```bash
python3 scripts/brigade_intro.py
```

Set `BRIGADE_NO_ANIM=1` to always get the static frame.

## Repository layout

```
brigade/
├── SKILL.md                    # the orchestrator playbook (what Claude reads)
├── .claude-plugin/             # plugin and marketplace manifests
├── hooks/
│   ├── hooks.json              # the guard on protected paths, the pane
│   ├── register.tsx            # pane, line above the prompt, notices
│   └── log.ts                  # from the run log to tickets
├── types/index.d.ts            # what the pane keeps in session state
├── scripts/
│   ├── house.py                # config, risk, rules, guard
│   ├── stats.py                # numbers from the run log
│   ├── station.sh              # open · diff · verdict · merge · close
│   └── brigade_intro.py        # kitchen-pass intro animation
├── tests/
│   ├── pane.test.tsx           # the pane: claude plugin test .
│   ├── house_test.sh           # config, guard, risk and rules
│   ├── stats_test.sh           # the numbers on a known log
│   └── station_test.sh         # the whole station cycle on a throwaway repo
├── references/
│   └── providers.md            # per-provider adapter invocations
├── assets/
│   └── config.example.json     # default .brigade/config.json
└── docs/
    └── banner.svg              # the animated banner above
```

## Design notes

- **The chef never cooks.** Its only outputs are the menu and the tickets
  (plus trivial, declared integration fixes at service). This keeps the
  planning context clean for the whole run.
- **Tickets are context-free.** Each one carries its own repo context, an
  explicit file scope, and objectively checkable acceptance criteria — a
  cook with zero conversation history must be able to fire it.
- **The pass tastes the plate, not the story.** The cook's self-report is
  never accepted as evidence; only the real diff is. An approval names one
  commit: if the branch moves afterwards, the merge is refused.
- **Refires go back to the same cook.** Context preservation (session
  resume or message replay) is what makes the second firing cheaper than
  the first.
- **Failure doctrine:** refire once on the same provider → fall back to the
  chef's provider → report everything in the summary. One burned dish never
  stops service.

## License

[MIT](LICENSE) — cooked by [Giorgio Gramegna](https://github.com/itboy79),
the Crypto Chef. **Cook the code. Ship the dish.** 👨‍🍳

*Escoffier invented multi-agent orchestration in 1903. We just added git
worktrees.*

---

Built by [MiraiLab](https://mirailab.it) · sibling of
[Cerebro](https://github.com/itboy79/cerebro) · MIT
