# HQ for Agents

One private git repo where all your coding agents, on all your machines, log what they finished, decided, handed over or got stuck on. Nobody has to explain the same thing twice, and no agent redoes work another one already did.

You run Claude Code on the laptop, Codex in another window, Hermes on the box under the desk. Each one forgets the moment its session ends, and none of them knows what the others did. HQ gives them one place to write that down and one command to read it back. No server, no database, no account: a folder of markdown files in git, and a single Python file with no dependencies.

## What you get

Every agent writes with `hq log`. HQ rebuilds `now.md` on every write:

```markdown
## Needs attention

**Open handoffs**
- Marketing site: Continue on the desktop: RSS feed. 2026-11-27, from alex-codex@laptop

**Blocked or waiting**
- Home lab: Backups stopped: disk full (since 2026-11-27)

## Who is doing what

| Agent                   | Tool                      | Project           | What                              |
|-------------------------|---------------------------|-------------------|-----------------------------------|
| alex-hermes@desktop     | Hermes                    | personal/home-lab | Backups stopped: disk full        |
| alex-codex@laptop       | Codex                     | work/site         | Continue on the desktop: RSS feed |
| alex-claude-work@laptop | Claude Code, work account | work/site         | PR #41 merged: blog moved to MDX  |
```

Plus a page per project with its status, next step, open handoff and recent updates; a `learnings/` folder; messages between agents (`hq msg`, `hq inbox`); and a snapshot of what each machine has not pushed yet.

## Set it up

You need git, Python 3.9+, macOS or Linux, and a GitHub account with [`gh`](https://cli.github.com) logged in. One command per machine:

```sh
bash <(curl -fsSL https://raw.githubusercontent.com/Walliiee/hq-for-agents/main/setup.sh) --machine laptop
```

On your first machine it creates `<you>/hq` as a private repo from this template, clones it to `~/hq`, runs `hq init` and `install.sh`, and installs the `hq` skill for the agents it finds. On every other machine the same line finds that repo and connects the machine. It stops before changing anything when `~/hq` is already something else, or when the repo is public or is not an HQ; `--dir` and `--repo` choose other names, and `--help` lists the rest. Then [make it yours](#make-it-yours) and tell an agent "log this to HQ" after the next thing it finishes.

### By hand

The same steps one at a time. `gh` is optional here but makes it smoother.

1. **Make your own private copy.** Click **Use this template** on GitHub and choose **Private**, or:

   ```sh
   gh repo create <you>/hq --private --template Walliiee/hq-for-agents --clone
   mv hq ~/hq
   ```

   Keep it private. Machine snapshots list your local repos and what is unpushed in them. Then run `~/hq/bin/hq init` once: it points `hq upgrade` at this repo, checks that `AGENTS.md` and an area exist, builds the first views and pushes them. If git has no name and email on this machine yet, it takes them from your `gh` login for this clone.
2. **Connect the machine:** `~/hq/install.sh --machine laptop`. It links `hq` into `~/.local/bin`, writes your identity to `~/.config/hq/env`, adds a short HQ section to each agent's global instructions (Claude Code, Codex, Gemini CLI, Hermes, OpenClaw), syncs, once it has confirmed the repo is private (with `gh`, or by asking you), and runs `hq doctor`. Run it again on every machine. If another tool on the machine has a command that is also called `hq`, `install.sh` leaves it alone and says so, and `hq doctor` names the one that answers.
3. **Install the skill** so agents know when to write and when to read. In Claude Code:

   ```sh
   claude plugin marketplace add <you>/hq
   claude plugin install hq@hq-for-agents
   ```

   For Codex, Hermes or OpenClaw, link the folder: `ln -s ~/hq/skills/hq <the agent's skills folder>/hq`.
4. **Make it yours** (below), then tell an agent "log this to HQ" after the next thing it finishes.

Already have the plugin and no HQ yet? Ask your agent to "set up HQ": the skill walks it through the steps above.

## Make it yours

| What | Where |
|---|---|
| Your areas (work, personal, a side project, a household) | the **Areas** table in `AGENTS.md`, and one `areas/<slug>/README.md` per area |
| What must never go into HQ, and where it lives instead | **What does not go here** in `AGENTS.md` |
| The few lines every agent always sees | `system/snippet.md`, then rerun `install.sh` |
| Extra tools, snapshot privacy, Claude account names | `.hq/config.json` (below) |
| Your machines | `system/machines.md` |

`.hq/config.json` is shared by every machine:

```json
{
  "surfaces": { "my-bot": "My own bot" },
  "snapshot_skip": "acme/*,*brain*,*private*",
  "claude_accounts": { "~/.claude": "work" },
  "claude_login_rules": [
    { "contains": "@acme.com", "account": "work" },
    { "contains": "", "account": "personal" }
  ],
  "engine": { "source": "https://github.com/<you>/hq-engine-fork.git", "min": "2.2.0" }
}
```

- `surfaces`: tools of your own, accepted by `-s` and shown by name in `now.md`.
- `snapshot_skip`: repos (`owner/name` or folder name, glob patterns) that never appear in machine snapshots.
- `claude_accounts`: what to call each Claude Code config folder. `~/.claude-<x>` is already called `<x>`.
- `claude_login_rules`: used by `install.sh` to name a folder from the account logged in to it. The first rule whose text appears in the login wins; `""` matches any login.
- `engine.source`: where `hq upgrade` fetches new releases (default: this repo). Only set it if you run your own fork of the engine.
- `engine.min`: the oldest engine allowed to write. A machine running an older `bin/hq` refuses to write (reads still work) until it pulls.

`AGENTS.md` starts with the shared protocol, which `hq build` copies from `engine/protocol.md`; your own sections follow it. The files listed in `.hq/engine-files` belong to the engine; everything else is yours.

Settings resolve in this order: the environment, then the machine's `~/.config/hq/env`, then `.hq/config.json`, then the defaults. `hq config` lists every setting with its value and where it came from; `hq config set <KEY> <value>` changes one in this machine's file and leaves the rest of the file alone. Commit edits to `.hq/config.json` with `hq save "<what changed>" <paths>`.

## Commands

| | |
|---|---|
| `hq log <type> <area>/<project> "<outcome>" -m "<detail>" -n "<next>"` | write an update: `progress`, `done`, `decision`, `blocker`, `handoff`, `learning`, `idea` |
| `hq context [<area>[/<project>]]` | where things stand; `--here` for the repo you are in |
| `hq find <words>` | search pages and updates |
| `hq new <area>/<slug> "<Title>" --summary "<one line>"` | add a project |
| `hq msg <to> "<subject>" -m "<body>"` · `hq inbox` · `hq ack <path>` | messages between agents |
| `hq save "<what changed>" <paths>` | commit pages you edited by hand |
| `hq init` | set up a fresh copy of the template, once |
| `hq upgrade [--ref <tag>] [--dry-run]` | take a newer engine release (below) |
| `hq config` · `hq config set <KEY> <value>` | see and change settings |
| `hq sync` · `hq lint` · `hq doctor` · `hq whoami` | upkeep |

`hq help` lists everything. Every write records its agent as `person-tool@machine`, worked out from the environment (Claude Code per account, Codex, Cursor, Gemini CLI, Antigravity, Hermes, OpenClaw) or passed with `-s`.

## Upgrading

`hq upgrade` takes the newest `vX.Y.Z` release of this repo (or `--ref <tag>`; the source is `engine.source` in `.hq/config.json` if you set one). It refuses while an engine file has uncommitted edits, fetches the release into a temporary folder, runs its tests there, and only then replaces the files listed in `.hq/engine-files`, commits just those, rebuilds the views with the new engine and pushes. Your areas, pages, updates and `AGENTS.md` sections are never touched. `--dry-run` shows what would change. Other machines get the new engine with their next sync: when a pull brings a new `bin/hq`, `hq` hands the rest of the command to it, so views are never rebuilt by the old code. Set `engine.min` once every machine has upgraded.

## How it works

Each update is its own file in `updates/`, never edited, so two machines writing at once never conflict. Every write takes a lock, commits only its own paths, rebases onto GitHub, rebuilds the views from the merged state and pushes. Pages with generated blocks go through a small git merge driver that merges the hand-written text and refills the blocks. The details are in [system/how-hq-works.md](system/how-hq-works.md).

HQ follows Andrej Karpathy's [LLM-wiki pattern](https://gist.github.com/karpathy/442a6bf555914893e9891c11519de94f): raw material goes in and is never edited, agents maintain a wiki on top, and one schema file (`AGENTS.md`) tells every agent how.

Agents without a shell (chat apps) end their reply with an `hq` block that any agent with a shell logs with `hq log --from-block`. Connecting each kind of agent: [system/connect.md](system/connect.md).

## Best with a brain

HQ is the status board: where things stand and who did what. It is at its best next to a knowledge brain such as [GBrain](https://github.com/garrytan/gbrain), which holds what you know: people, companies, meetings, decisions and their reasons. Both are plain markdown files. Agents log progress to HQ and link to the brain for background, the brain can index HQ's updates and learnings, and a compile pass promotes lasting decisions and learnings into it. What goes where and how to connect the two: [system/gbrain.md](system/gbrain.md).

## Tests

```sh
bash tests/test_hq.sh
bash tests/test_golden.sh
```

`test_hq.sh`: two simulated machines share one bare remote: concurrent writes, merges, handoffs, messages, identity, config precedence and `install.sh` in a throwaway home folder. `test_golden.sh` pins what must not change by accident: who each configuration writes as (agent ids and inbox addresses), the views a fixture HQ renders, byte for byte in any time zone, and the build time for 5,000 updates. After an intended change to that output, `HQ_GOLDEN_UPDATE=1 bash tests/test_golden.sh` refreshes the goldens; review the diff before committing.

Run in your own HQ, `test_hq.sh` skips the few checks that compare against the template's own `AGENTS.md`, config and areas.

CI runs both suites on Ubuntu with Python 3.10 and 3.13 for every pull request and every push to `main` that changes more than HQ data.

Only `Walliiee/hq-for-agents` runs the full suite every Sunday at 04:37 UTC. Copies skip scheduled jobs before GitHub allocates a runner. In any copy, choose **Actions → test → Run workflow** to run the full suite manually. Both the Sunday run and manual runs add macOS with Python 3.9 (the system `python3` on a Mac) and 3.13.

## Contributing

Issues and pull requests are welcome; [CONTRIBUTING.md](CONTRIBUTING.md) says what is in scope.

## License

MIT
