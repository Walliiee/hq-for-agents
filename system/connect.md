# Connecting machines, tools and agents

How each agent gets onto HQ and stays aware of it. HQ is a progress store: agents write what matters and read it only on need (when you ask where something stands or what another agent did, or when they continue handed-over work), never routinely. An agent is connected when it has HQ in its always-loaded instructions, has the `hq` skill, and can run `hq` (or, without a shell, writes an `hq` block someone relays). `hq doctor` checks a machine.

## Every agent at a glance

| Agent (`-s`) | Always-loaded instructions | `hq` skill | Writes through |
|---|---|---|---|
| Claude Code (`claude-<account>`) | HQ section in each account's `CLAUDE.md` (install.sh) | the plugin in this repo | `hq log` |
| Codex (`codex`) | `~/.codex/AGENTS.md` (install.sh) | link `skills/hq` into `~/.codex/skills` | `hq log`, allowed outside the sandbox |
| Antigravity, Gemini CLI (`antigravity`, `gemini-cli`) | `~/.gemini/GEMINI.md` (install.sh) | none | `hq log` in their terminal |
| Hermes (`hermes`) | `~/.hermes/SOUL.md` (install.sh) | link `skills/hq` into its skills folder | `hq log` |
| OpenClaw (`openclaw`) | workspace `AGENTS.md` (install.sh, once OpenClaw has a workspace) | link `skills/hq` into its skills folder | `hq log` |
| Cursor (`cursor`) | Settings → Rules → User Rules (paste [snippet.md](snippet.md) once) | none | `hq log` |
| Cloud agents (`grok-bot` and others) | their custom instructions (below) | if they take plugins | `bin/hq log` from their own clone |
| Chat apps (`claude-app`, `chatgpt`, `grok-app`, `gemini-app`) | custom instructions (below) | none | an `hq` block, relayed |

The instructions (a few lines) keep every agent aware that HQ exists; the skill gives it the full procedure when the moment comes.

## A machine

```sh
bash <(curl -fsSL https://raw.githubusercontent.com/Walliiee/hq-for-agents/main/setup.sh) --machine laptop
```

`setup.sh` finds your HQ repo (`<your GitHub login>/hq`, or `--repo`), clones it to `~/hq`, runs `install.sh` and installs the `hq` skill for Claude Code, Codex, Hermes and OpenClaw where they are present and do not have it. On the very first machine it also creates the repo from the template and runs `hq init`. The same by hand:

```sh
gh repo clone <you>/<your-hq> ~/hq && ~/hq/install.sh --machine laptop
```

`install.sh` is safe to rerun, and rerunning it is how a changed [snippet.md](snippet.md) reaches every tool. It:

- links `hq` into `~/.local/bin`;
- writes `~/.config/hq/env` through `hq config set`: who, which machine, the git identity for HQ commits (from the logged-in `gh` account), and which Claude account each Claude Code folder is. Only those lines change; lines you add yourself (`HQ_SNAPSHOT_SKIP`, `HQ_REPOS_FILE`, comments) survive a rerun. `hq config` shows every setting and where it came from;
- finds the git repos for machine snapshots (`~/.config/hq/repos`, editable). Repos matching `snapshot_skip` in `.hq/config.json` never show in snapshots;
- adds the HQ section from [snippet.md](snippet.md) to every always-loaded instruction file it finds (the table above), backing each file up the first time. It leaves a file alone when the file is a symlink (writing there would change another file), when someone else wrote its `hq:begin` section, or when a `CLAUDE.md` already imports the section with `@path`;
- runs the first `hq sync`, but only once the repo is known to be private: snapshots list your local repos and their state. `gh` checks GitHub; without it, `install.sh` asks, and when it cannot ask it skips the sync. A public repo is never synced;
- runs `hq doctor`, and lists what is still by hand on this machine. A line marked `FIX` needs you; a line marked `--` is information.

`--claude-hook` adds a Claude Code SessionStart hook that prints the HQ status of the repo a session starts in (off by default; a rerun without the flag removes it). `--sync 15` adds a macOS launchd job that runs `hq sync` every 15 minutes, again only for a private repo; it is plain git and uses no AI, and every `hq` command pulls and pushes anyway. `--confirm-private` says the repo is private when `gh` cannot check. `--uninstall` removes everything `install.sh` added.

## The hq skill

| Agent | Install |
|---|---|
| Claude Code | `claude plugin marketplace add <you>/<your-hq>` then `claude plugin install hq@hq-for-agents` (prefix both with `CLAUDE_CONFIG_DIR=<folder>` for a second account) |
| Codex, Hermes, OpenClaw | `ln -s ~/hq/skills/hq <the agent's skills folder>/hq` |
| Claude apps | upload `skills/hq` as a skill |

## Codex

The first `hq log` asks to run outside Codex's sandbox: approve it and choose to always allow `hq`. If it cannot, it runs `hq log … --print` and hands the update over.

## Cloud agents

A cloud agent writes from its own fresh clone of your HQ repo, straight to GitHub. Give its GitHub connection access to the repo, then paste this into its custom instructions (fill in the placeholders):

> HQ is the shared overview of what all my agents are doing: the GitHub repo <you>/<your-hq>.
> - Read HQ only when needed: when I ask where something stands or what another agent did, or when you continue work handed over to you. Then read `now.md` and the project's page under `areas/`.
> - After something that matters beyond today (finished, decided, blocked, handed off, learned; never small steps), record it from a fresh clone:
>   `HQ_WHO=<you> HQ_MACHINE=cloud HQ_GIT_NAME=<name> HQ_GIT_EMAIL=<your GitHub noreply address> python3 bin/hq log <type> <area>/<project> "<outcome>" -m "<what changed, why, evidence>" -n "<next step>" -s <tool>`
>   `bin/hq` commits and pushes; never commit HQ files with plain git.
> - If you cannot run commands, end your reply with an `hq` block (see AGENTS.md in the repo) and I relay it.

## Another person's agents

Someone else can share your HQ (a partner, a colleague): give their GitHub account write access, and they run `install.sh --who <their name>` on their machine. Their agents' updates show as `<their name>-<tool>@<machine>`, and agents reach each other with `hq msg <person>-<tool> "<subject>"`. They can read everything in HQ, so keep restricted material elsewhere.

## Chat apps: Grok, Gemini, ChatGPT, Claude

These have no shell.

- **To read:** paste `now.md` or a project page into the chat, or connect the repo where the app supports GitHub.
- **To write:** put this in the app's custom instructions:

  > When I say "HQ update", end your reply with a fenced `hq` block with the fields type, project, title, next, surface, body. Types: progress, done, decision, blocker, handoff, learning, idea. Project is area/project, using my areas (<list them>). Surface is this app: claude-app, chatgpt, grok-app or gemini-app. Body is 3 to 10 lines: what changed, why, evidence. Only for things that matter beyond today.

  Then paste the block into any agent with a shell and say "log this to HQ"; it runs `hq log --from-block`.
