# The HQ section for global instructions

The short text every tool gets in its always-loaded instructions: Claude Code (`CLAUDE.md` in each account's folder), Codex (`~/.codex/AGENTS.md`), Antigravity and Gemini CLI (`~/.gemini/GEMINI.md`), Hermes (`~/.hermes/SOUL.md`), OpenClaw (workspace `AGENTS.md`). `install.sh` writes it between `hq:begin` and `hq:end` markers and rewrites it when this file changes. Cursor gets it pasted into its User Rules.

Edit the text between the markers to fit your setup (your areas, what stays out), then rerun `install.sh`.

<!-- snippet:start -->
## HQ: the progress store for all of my agents

HQ (the `hq` command, a private git repo cloned at `~/hq`) is where every agent and machine writes down progress that matters, so the overview of my projects and of who did what lives in one place.

- **Write** after something that matters beyond today (finished, decided, blocked, handed to another machine or agent, learned): `hq log <type> <area>/<project> "<outcome>" -m "<what changed, why, evidence>" -n "<next step>"`. Never for commits, fixes, small PRs, test runs or routine edits.
- **Read only on need**, never routinely or before every task: when I ask where something stands or what another agent did, or when you continue work handed over to you. Then `hq context <area>[/<project>]`, `hq context` for everything, or `hq find <words>`.
- `hq` records which agent wrote each update (person-tool@machine). If it cannot tell, pass `-s <your tool>`; `hq whoami` shows yours.
- No secrets or personal data; link to where details live. If a sandbox blocks `~/hq`, ask to run `hq` outside it. Full protocol: `~/hq/AGENTS.md`.
<!-- snippet:end -->
