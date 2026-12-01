# Surfaces

Every tool that writes to HQ, the name `hq` records for it (`-s`), and how `hq` recognises it. Every update says which agent wrote it as `person-tool@machine`, so it is always clear who added what; `now.md` shows each agent's latest update under "Who is doing what". Connecting each tool is in [connect.md](connect.md).

| Tool (`-s`) | Recognised from |
|---|---|
| Claude Code (`claude-<account>`, or `claude-code`) | `CLAUDECODE` plus the config folder: `~/.claude-<x>` writes as `claude-<x>`; any folder can be named with `--claude-account`, `HQ_CLAUDE_ACCOUNTS`, `claude_accounts` or `claude_login_rules` in `.hq/config.json` |
| Codex (`codex`) | `CODEX_THREAD_ID`, `CODEX_SANDBOX` and related variables |
| Gemini CLI (`gemini-cli`) | `GEMINI_CLI` |
| Antigravity (`antigravity`) | `ANTIGRAVITY*` variables |
| Cursor (`cursor`) | `CURSOR_AGENT`, `CURSOR_TRACE_ID` |
| Hermes (`hermes`) | `HERMES_SESSION*` |
| OpenClaw (`openclaw`) | `OPENCLAW_SESSION*`, `OPENCLAW_AGENT` |
| Grok Bot (`grok-bot`) | pass `-s grok-bot` |
| Chat apps (`claude-app`, `chatgpt`, `grok-app`, `gemini-app`) | an `hq` block relayed with `hq log --from-block` |
| A person by hand (`human`), the sync job (`hq-sync`) | pass `-s` |
| Your own tools | add them to `surfaces` in `.hq/config.json`, then pass `-s <name>` |

Use this page to note which tools are connected on which machine, if that helps you.
