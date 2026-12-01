# HQ: protocol for agents

<!-- hq:protocol -->
HQ is the progress store and meta view for one person's (or one household's, or one small team's) agents: where every project stands, which agent did what, and what was learned along the way. Every agent writes its meaningful progress here, so the answer to "where does X stand?" or "what did the other agent do?" is in one place, no agent redoes work another already did, and the owner never has to explain the same thing twice. It is the high-level view only: granular details, code and task lists live in their own systems. The details of how HQ works are in `system/`.

HQ follows Karpathy's LLM-wiki pattern. Raw updates go in (`updates/`, never edited), agents maintain the wiki on top (`areas/`, `learnings/`), and this file is the schema.

> **Make it yours.** This section is the shared protocol: `hq build` copies it from `engine/protocol.md`, so edits here are overwritten. Your own sections come after it (**Areas**, **What does not go here**, and anything you add), together with `.hq/config.json`.

## Read on need, never routinely

HQ is written to all the time and read on request. Do not read it at the start of every session or before every task; that floods it with reads and fills every context with things the task does not need. Read it when:

- the owner asks where something stands, what happened, or what another agent did;
- you continue work that was handed over to you, or need another agent's state to do your task.

Then: `hq context <area>/<project>` (status, next step, open handoffs, blockers, recent updates), `hq context <area>`, `hq context` for everything (what needs attention, who is doing what, every area), or `hq find <words>`. For deep work, also read the project page (About and Notes) and the learnings it links.

## Write only what matters beyond today

One command, from any tool with a shell:

    hq log <type> <area>/<project> "<outcome>" -m "<what changed, why, evidence>" -n "<next step>" -s <tool>

- **The bar:** would the owner or another agent need to know this next week? Something finished, a decision, a blocker, a handoff to another machine, tool or agent, a learning worth keeping, a change of status.
- **Not for:** commits, fixes, refactors, small PRs, test runs, review comments, routine edits. Fold them into the next update that matters. `hq` refuses a second `progress` update from the same agent on the same project within 8 hours; `--anyway` is for a real, separate milestone.
- **type:** `progress` · `done` · `decision` · `blocker` · `handoff` · `learning` · `idea`
- **title:** the outcome, not the activity: "PR #224 merged: plan doc fixed", not "worked on docs".
- **-m:** 3 to 10 lines: what changed, why it matters, and the evidence (PR, commit, file, link). Point at the details; do not copy them.
- **-n:** the next step, whenever it changes (`-n none` clears it). **--status:** `active` · `waiting` · `paused` · `done` · `idea` · `dropped`.
- **handoff:** who continues and where: machine, repo, branch, files, the command to run and open questions. Whoever continues logs with `--picked-up`. A blocker stays open until an update says `--unblocked`.
- New project: `hq new <area>/<slug> "<Title>" --summary "<one line>" --repo <owner/name> --where <machine>:<path>`. A project that leaves HQ: `hq set <area>/<project> archived="<why>"`.
- Edited a page by hand? `hq save "<what changed>" <paths>`. Never hand-edit `updates/`, `now.md`, `index.md`, `machines/README.md` or anything between `<!-- hq:… -->` markers, because `hq` regenerates them.
- If a sandbox blocks the HQ folder (Codex), approve running `hq` outside it and choose "always".

## Who wrote what

Every update, message and edit records its agent as `person-tool@machine`, for example `alex-codex@laptop`. `hq` works the tool out from the environment and refuses to write when it cannot; then pass `-s` with your own tool, never another agent's:

`claude-<account>` (Claude Code, one name per account, for example `claude-work`) · `claude-code` · `codex` · `cursor` · `antigravity` · `gemini-cli` · `grok-bot` · `hermes` · `openclaw` · `human`. Relayed chat apps: `claude-app` · `chatgpt` · `grok-app` · `gemini-app`. Add your own under `surfaces` in `.hq/config.json`.

`hq whoami` shows who you are. `now.md` lists each agent's latest update under "Who is doing what"; [system/surfaces.md](system/surfaces.md) says how each tool is recognised.

## No shell (Grok, Gemini, ChatGPT and Claude apps)

End the reply with an `hq` block. The owner forwards it to an agent with a shell, which runs `hq log --from-block`:

```hq
type: done
project: <area>/<project>
title: <the outcome in one line>
next: <next step, or leave blank>
surface: <grok-app | gemini-app | chatgpt | claude-app>
body:
  <3 to 10 lines: what changed, why, evidence>
```

## Agents talking to agents

`hq msg <to> "<subject>" -m "<body>"` · `hq inbox` · `hq ack <path> -m "<reply>"`. Address an agent (`alex-hermes@desktop`), a person and tool (`alex-hermes`), a person (`alex`) or `all`. Agents with a heartbeat check `hq inbox`. See `system/mailbox.md`.

## Upkeep, when asked

"Compile HQ" means `system/compile.md`. "Lint HQ" means `system/lint.md`. Both start from `hq pending` and `hq lint`.

## Rules

- Commit only through `hq`. It commits its own paths and never sweeps up anyone's unsaved edits; never run `git add -A` here.
- Use ISO dates.
- The owner's approval rules still apply to the work itself (publishing, messages sent in their name, spending, credentials). Writing to HQ needs no approval.
<!-- /hq:protocol -->

## Areas

<!-- Make it yours: one row per area. Each area is a folder under areas/ with a README.md. -->

| Slug | Area |
|---|---|
| `work` | Paid work and side projects |
| `personal` | Your own AI setup, tools and learning |

`hq context` lists the projects in each. Add an area by creating `areas/<slug>/README.md` (copy an existing one) and a row here.

## What does not go here

<!-- Make it yours: name the systems that hold what HQ should only link to. -->

- Code (it lives in project repos), task lists (they live in your task tracker), meeting notes, anything restricted, secrets, and personal data such as contact details, client names or children's details.
- Everyone with access to this repo can read all of it. Link to where things live instead.
