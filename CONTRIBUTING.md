# Contributing

Thanks for helping. HQ stays small on purpose: one Python file with no dependencies, plain markdown, and git as the only transport.

## In scope

- Bugs in `bin/hq`, `install.sh`, the merge driver or the generated views.
- Detecting another coding agent or tool (`SURFACES` in `bin/hq`, `system/surfaces.md`, `install.sh`).
- Linux support and anything that makes the first ten minutes in the README smoother.
- Docs in `system/`, the `hq` skill, and the shared agent protocol in `engine/protocol.md` (`hq build` copies it into `AGENTS.md`; never edit the generated block there).

## Out of scope

- Windows (the engine uses `fcntl`).
- A server, database, web UI or hosted service.
- Packages (PyPI, Homebrew) and third-party Python dependencies.

<!-- workflow:start -->
## How work moves here

Stamped from one source that the maintainer keeps; an edit made here is overwritten.

1. Start by reading this file, then the open pull requests and issues. Check existing tests and skills first. Watch for recurring mistakes and misleading passes without a reminder.
2. A feature or bug worth a spec gets an issue: objective, requirements, done when.
3. One change, one branch, one writer; others review. Name the branch `<tool>/<issue>-<work>`, as in `codex/400-treehouse`.
4. Local work happens in a worktree; a cloud task uses its own checkout. Remove the worktree when the pull request merges.
5. Open a draft pull request at the first pushed commit and push every finished step, so no work waits on one machine. Keep its description current: done, remaining, decisions, tested, next.
6. Stopping or switching machine: push, update the pull request, then one `hq log handoff` where `hq` is installed.
7. Verify what the user sees on a real example. When fixing a miss, replay it and a case that already worked. Keep recurring lessons in the smallest useful test or skill. Try a second example before sharing a method. Keep private details local and skip extra process for one-offs. The builder never reviews its own work. Claude builds and Codex reviews, or the reverse, against the issue.
8. Merge at a head with green checks, a clean review and documents that match: the same pull request updates every guide, roadmap and issue it makes wrong. Never push to `main`. In this repo the maintainer merges.
<!-- workflow:end -->

## Before a pull request

- Run `bash tests/test_hq.sh` and `bash tests/test_golden.sh` (and both with `python3.9` if you have it): every check passes. CI runs both on macOS with Python 3.9 (the system `python3` on a Mac) and 3.13, and on Ubuntu with 3.10 and 3.13.
- A behaviour change comes with a check in `tests/test_hq.sh`. If it changes rendered views or agent ids on purpose, refresh the goldens with `HQ_GOLDEN_UPDATE=1 bash tests/test_golden.sh` and say why in the PR: a changed agent id strands messages sent to the old address.
- Keep `bin/hq` standard-library only and Python 3.9 compatible.
- Never commit a real HQ's content (updates, machine snapshots, names) in a fixture or an issue: snapshots list local repos and their state.

Open an issue first for anything bigger than a bug fix, so we can agree on the shape before you build it.
