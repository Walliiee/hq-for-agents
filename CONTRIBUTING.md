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

## Before a pull request

- Run `bash tests/test_hq.sh` and `bash tests/test_golden.sh` (and both with `python3.9` if you have it): every check passes. CI runs both on macOS with Python 3.9 (the system `python3` on a Mac) and 3.13, and on Ubuntu with 3.10 and 3.13.
- A behaviour change comes with a check in `tests/test_hq.sh`. If it changes rendered views or agent ids on purpose, refresh the goldens with `HQ_GOLDEN_UPDATE=1 bash tests/test_golden.sh` and say why in the PR: a changed agent id strands messages sent to the old address.
- Keep `bin/hq` standard-library only and Python 3.9 compatible.
- Never commit a real HQ's content (updates, machine snapshots, names) in a fixture or an issue: snapshots list local repos and their state.

Open an issue first for anything bigger than a bug fix, so we can agree on the shape before you build it.
