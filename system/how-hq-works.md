# How HQ works

The mechanics behind `hq`: what each file is, how status is worked out, and why two machines writing at once never collide. Read this before changing `bin/hq` or the layout.

## Files

| Path | What it is | Edited by |
|---|---|---|
| `updates/YYYY/MM/<date>-<project>-<title>.md` | One update. Frontmatter: `type`, `area`, `project`, `title`, optional `status`, `next`, `links`, `picked_up`, `unblocked`; plus `who`, `surface` (the tool, see [surfaces.md](surfaces.md)), `machine`, `date`, which together say which agent wrote it. The body is free text. | `hq log` only, never edited afterwards |
| `areas/<area>/README.md` | The area page. Frontmatter `title`, `summary`, `order`. The table between `<!-- hq:projects -->` markers is generated. | people and agents, plus `hq build` |
| `areas/<area>/<project>.md` | A project page. Frontmatter `title`, `area`, `summary`, `repo` (`owner/name`), `where` (`machine:path`), `links`, and `archived` (why it is no longer tracked in HQ; set with `hq set`). The block between `<!-- hq:live -->` markers is generated; About and Notes are written by hand. A project that outgrows one page becomes `areas/<area>/<project>/README.md`. | people and agents, plus `hq build` |
| `learnings/<slug>.md` | A durable learning: The learning, How to apply, Evidence. `hq log learning` creates one; a compile pass merges duplicates. | `hq log learning`, agents |
| `AGENTS.md` | The schema every agent follows. The block between `<!-- hq:protocol -->` markers is copied from `engine/protocol.md`, with the list of tools filled in; the sections after it (areas, what stays out of HQ) are the owner's. | the owner, plus `hq build` |
| `engine/protocol.md`, `.hq/engine-files` | The shared protocol, and the list of paths the engine owns (`hq upgrade` replaces only those, after the new release's tests pass in a temporary folder). | the engine, through `hq upgrade` |
| `now.md`, `index.md`, `machines/README.md` | Generated views. | `hq build` only |
| `log.md` | One line per update, edit, message or maintenance pass, appended. | `hq` only |
| `machines/<who>-<machine>.json` | That machine's local repo state. Repos matching `snapshot_skip` in `.hq/config.json` (or `HQ_SNAPSHOT_SKIP`; default `*brain*,*private*`) are left out. | `hq snapshot` on that machine |
| `mailbox/<to>/*.md` | Messages between agents; closed ones move to `mailbox/<to>/done/`. | `hq msg`, `hq ack` |
| `sources/` | Raw documents dropped in for a compile pass to digest. Never edited. | anyone |
| `.hq/compiled` | Names of the updates a compile pass has already folded into the pages. | `hq compiled` |

## How status is worked out

A project's state is computed from its updates, oldest first:

- **status:** the newest update that sets `status`. A project with updates but no status is `active`; one with no updates is `idea`.
- **next:** the newest update that sets `next`. `-n none` writes an empty value, which clears it.
- **open handoff:** the newest `handoff` update, until a later update carries `picked_up: true`.
- **blocked:** the newest `blocker` update, until a later update carries `unblocked: true`.
- A status of `done` or `dropped` closes both.

Dates carry milliseconds, so two updates written in the same second still sort correctly. Builds are deterministic: "quiet for 21 days" and similar checks count from the newest update in HQ, not from the clock, so rebuilding unchanged data never produces a diff.

## Writing without collisions

Every write command takes a lock (`.git/hq.lock`), so commands on one machine queue up. Then:

1. It writes its own files: the update, its line in `log.md`, a learning, a message.
2. It refreshes this machine's snapshot and rebuilds every view.
3. It commits only the paths it owns, plus regenerated views. A file that already had someone's unsaved edits before the command started is left out, so it is never swept into this commit. Its view refreshes when those edits are saved.
4. It rebases onto GitHub, rebuilds the views from the merged state, and pushes, retrying if another machine pushed first.

Git merges are set up in `.gitattributes`:

- `log.md` and `.hq/compiled` use git's `union` driver: both sides' lines are kept.
- Pages with generated blocks use the `hq` merge driver (`hq merge-driver`, configured by `hq` itself in `.git/config`). It empties the generated blocks, three-way merges the hand-written text, and leaves the blocks for the next build to refill. Fully generated files keep the incoming version and are rebuilt.
- Updates and messages are new files, so they never conflict.

A real conflict happens only when two machines edit the same hand-written lines of the same page. Then `hq` aborts the rebase, keeps the local commit, and says which file clashed. To resolve it, run `cd ~/hq && git pull --rebase origin main`, fix the file, `git add` it, `git rebase --continue`, then `hq sync`. If someone's uncommitted edits clash with incoming changes while `hq` pulls, those files are reset to match GitHub and the edits are kept in `git stash`. Conflict markers are never committed: `hq` refuses any file that contains them.

## Versions across machines

Machines pull at different times, so for a while some run an older `bin/hq` than others. Two rules keep the views consistent:

- **Re-exec after pull.** When a pull brings a different `bin/hq`, `hq` finishes the command it was running (your update is committed), skips rebuilding the views with the code already in memory, and hands over to the new engine (`hq sync --no-snapshot`), which rebuilds and pushes. A read that pulls first (`hq context`, `hq inbox`) runs again on the new engine before it prints anything.
- **`engine.min`.** In `.hq/config.json`, `"engine": {"min": "X.Y.Z"}` makes an older engine refuse every write, `hq build` included, with "run `git -C <hq> pull` first". Reads keep working. The minimum is read again after every pull: if it has just risen past the running engine, the update stays committed locally and nothing is rebuilt or pushed until the machine has a newer engine (`hq upgrade` is never refused). `hq doctor` shows the engine version and the minimum.

## Offline and sandboxed agents

If GitHub cannot be reached, `hq` still commits locally and says so. The next `hq` command that has network pushes everything that is waiting, and so does `hq sync`. If a sandbox stops `hq` writing to `~/hq` at all (Codex's default), approve running `hq` outside the sandbox and choose "always". `--print` prints the update without writing it, so it can be handed to another agent.

## Identity

`install.sh` writes `~/.config/hq/env`: `HQ_WHO` (the person), `HQ_MACHINE`, and the git identity for HQ commits. The tool is passed with `-s` or guessed from the environment (Claude Code, Codex, Cursor and Gemini CLI set recognisable variables). An agent's address is `<who>-<tool>@<machine>`, for example `alex-codex@laptop`. Settings resolve in this order: the environment, then `~/.config/hq/env`, then the repo's `.hq/config.json`, then the built-in defaults.

## Machine snapshots

`hq snapshot` (run by every `hq log` and `hq sync`) records, for each repo in `~/.config/hq/repos`: branch, commits ahead of its remote, local branches with commits on no remote, uncommitted and untracked files, and the last commit. The repo list is found once by scanning the home folder three levels deep, skipping hidden folders and Library. `hq snapshot --discover` rescans it; the file can also be edited by hand. Snapshots only rewrite their file when something changed.
