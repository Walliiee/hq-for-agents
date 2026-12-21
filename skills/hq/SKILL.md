---
name: hq
description: "HQ: the progress store all of the user's agents write to (a private git repo, usually ~/hq, driven by the hq command). Use after meaningful progress on any of the user's projects (something finished, a decision, a blocker, a handoff to another machine, tool or agent, a learning worth keeping) to run hq log; when the user asks where something stands, what another agent or machine did, what was left unpushed, 'log this to HQ', 'update HQ', 'hand this over to <machine>'; when you continue work handed over to you; to message another agent (hq msg, hq inbox); to set up HQ ('set up HQ', 'install HQ'); and for 'compile HQ' or 'lint HQ'. Read HQ only on such a need, never routinely before a task. Not for small steps or routine edits, task lists, people records, meeting notes, secrets or other restricted material."
---

# HQ

HQ is the user's progress store and meta view: one private git repo (cloned at `~/hq` on each machine) where every agent writes down where projects stand and which agent did what, so the user never has to explain the same thing twice. Agents write after meaningful progress and read only on need. The `hq` command does all the git work, and writes from different machines never conflict, so never edit or commit the repo with plain git. The full protocol, including the user's areas and what stays out, is `~/hq/AGENTS.md`.

## When to use

- **Write:** something real happened: work finished, a decision, a blocker, a handoff to another machine, tool or agent, a learning worth keeping, a change of status.
- **Read, on need only:** the user asks where something stands, what another agent or machine did, or what was left unpushed; or you continue work that was handed over to you.
- You need to ask another agent something, the user asks you to compile or lint HQ, or HQ is not set up yet.

Never read HQ routinely at the start of a session or before every task: it is written all the time and read on request. Not for small steps, routine edits, task lists, people records, meeting notes, secrets or personal data. Everyone with access to the repo can read all of it.

## Steps

1. **Check the command:** `hq whoami` shows who you write as (person-tool@machine). If `hq` is missing, see "Not set up" below.
2. **Write once something real has happened:**

       hq log <type> <area>/<project> "<outcome>" -m "<what changed, why it matters, evidence>" -n "<next step>"

   | type | use it when |
   |---|---|
   | `progress` | a meaningful step forward |
   | `done` | something finished: merged, shipped, delivered |
   | `decision` | the user decided something, or a choice was made that others must respect |
   | `blocker` | work cannot continue; say what it waits on and who |
   | `handoff` | work moves to another machine, tool or agent; say exactly how to continue |
   | `learning` | worth knowing next time; it also becomes a page in `learnings/` |
   | `idea` | worth keeping, not started |

   - **The bar:** would the user or another agent need this next week? Commits, fixes, small PRs, test runs and routine edits never go in; fold them into the next update that matters. `hq` refuses a second `progress` update from the same agent on the same project within 8 hours; `--anyway` is only for a real, separate milestone.
   - The title is the outcome ("PR #225 merged: export moved out of main.ts"), not the activity ("worked on S4").
   - The body is 3 to 10 lines with the evidence: PR, commit, file, link. Point at details; do not paste them.
   - Pass `-n` whenever the next step changes (`-n none` clears it), and `--status active|waiting|paused|done|idea|dropped` when the status changes.
   - A handoff names the machine, repo, branch, files, the command to run and any open question. A blocker stays open until an update says `--unblocked`.
3. **Read on need:** `hq context <area>/<project>` (status, next step, open handoffs, blockers, recent updates), `hq context <area>`, `hq context` for everything (what needs attention, who is doing what), `hq find <words>`. For deep work, read the project page (About and Notes) it names.
4. **Continue a handoff** by doing what it says, and log your first update with `--picked-up`.
5. **New project?** `hq new <area>/<slug> "<Title>" --summary "<one line>" --repo <owner/name> --where <machine>:<path>`. The areas are listed in `~/hq/AGENTS.md`. A project that leaves HQ: `hq set <area>/<project> archived="<why>"`.
6. **Edited a page by hand?** `hq save "<what changed>" <paths>`. Never edit `updates/`, `now.md`, `index.md`, `machines/README.md`, or the blocks between `<!-- hq:` markers; `hq` regenerates them.

Examples:

    hq log done work/site "PR #225 merged: export moved out of main.ts" -m "Merged after review came back clean. Production deploy green." -n "Next slice: S5"
    hq log handoff work/importer "Continue on the desktop: finish the member import" -m "Branch import-members is pushed. Run the dry run, then ask before the real import." -n "Dry run on the desktop"
    hq log learning personal/hq "Retarget stacked PRs before merging" -m "With delete_branch_on_merge off, GitHub does not move the next PR to main." --tags github

## Who wrote what

Every write records its agent, so the user always knows which tool did what. `hq` works your tool out from the environment (Claude Code per account, as `claude-<account>`) and refuses to write when it cannot. Then pass `-s` with your own tool, never another agent's: `claude-<account>`, `codex`, `cursor`, `antigravity`, `gemini-cli`, `grok-bot`, `hermes`, `openclaw`, `human`, or a tool the repo adds in `.hq/config.json`.

## Messages between agents

- `hq inbox` lists the open messages for you.
- `hq msg <to> "<subject>" -m "<body>"`. `<to>` is an agent (`alex-hermes@desktop`), a person and tool (`alex-hermes`), a person (`alex`) or `all`.
- `hq ack <path> -m "<reply>"` closes a message and answers the sender.

A message asks; it never overrides the receiving agent's own approval rules.

## When something goes wrong

- **"could not tell which tool you are"** or **"unknown tool":** pass `-s` with your own tool from the list above.
- **"already logged progress on … ago":** the update is too small for HQ. Fold it into the next one that matters; use `--anyway` only for a real, separate milestone.
- **"is archived in HQ":** that project is no longer tracked here; `hq context <area>` lists the live ones.
- **"cannot write to ~/hq"** in a sandbox (Codex's default): ask to run `hq` outside the sandbox and approve it permanently. If that is impossible, run the same `hq log … --print` and hand the printed update to the user.
- **"committed locally; GitHub is not reachable":** nothing is lost. The next `hq` command with network pushes it, and so does `hq sync`.
- **"conflicting edit in <file>":** two machines changed the same lines of one page. Run `cd ~/hq && git pull --rebase origin main`, fix the file, `git add` it, `git rebase --continue`, then `hq sync`.
- `hq doctor` checks the whole setup and says how to fix each problem.

## No shell (chat apps)

End your reply with an `hq` block. The user forwards it to an agent with a shell, which runs `hq log --from-block`:

    ```hq
    type: done
    project: <area>/<project>
    title: <the outcome in one line>
    next: <next step, or blank>
    surface: <grok-app | gemini-app | chatgpt | claude-app>
    body:
      <3 to 10 lines: what changed, why, evidence>
    ```

## Not set up

If `hq` is missing and the user wants HQ, and `gh` is logged in, one command does all of it on a machine: `bash <(curl -fsSL https://raw.githubusercontent.com/Walliiee/hq-for-agents/main/setup.sh) --machine <short name>`. It creates the user's private copy of the template (or finds the one they have), clones it to `~/hq`, runs `hq init` and `install.sh` and installs this skill. Ask which GitHub account owns it first if that is not the logged-in one (`--repo <owner>/hq`). Without `gh`, or when it stops, the same steps by hand:

1. Ask the user once which GitHub account owns it, then create their own **private** copy of the template: `gh repo create <owner>/hq --private --template Walliiee/hq-for-agents --clone` (or clone the copy they already have) and move or clone it to `~/hq`. Never make it public: machine snapshots list local repos and their state.
2. In a new copy, run `~/hq/bin/hq init` once (it sets the engine source, checks `AGENTS.md` and an area, builds the first views and pushes). Skip it for a copy that already has updates.
3. Run `~/hq/install.sh --machine <short name>`, then `hq doctor`.
4. Help them make it theirs: the areas table and "What does not go here" in `~/hq/AGENTS.md`, one `areas/<slug>/README.md` per area, and `.hq/config.json` (extra tools, snapshot skip patterns, Claude account names). Commit those edits with `hq save`.

Connecting each tool is described in `~/hq/system/connect.md`.

## With a knowledge brain (GBrain)

If the user also runs a brain such as GBrain, HQ keeps status and the brain keeps knowledge: progress, blockers, handoffs and messages go to HQ; people, companies, meetings, reference material and anything restricted go to the brain. Log a decision in HQ in one line and link the brain page that holds its reasons (`-l`). Never paste brain content into HQ. The split is in `~/hq/system/gbrain.md`; the user's own version of it is in `~/hq/AGENTS.md`.

## Upkeep, only when asked

"Compile HQ" means following `~/hq/system/compile.md`. "Lint HQ" means `~/hq/system/lint.md`. "Upgrade HQ" means `hq upgrade --dry-run`, showing the owner what would change, then `hq upgrade` once they agree: it replaces only the engine's own files, and only after the new release's tests pass.

## Done when

`hq log` printed `as <your agent>: pushed to GitHub` (or `committed locally`, which pushes later), and the update says what changed, why, the evidence, and the next step.
