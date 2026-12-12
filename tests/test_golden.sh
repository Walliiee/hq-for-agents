#!/bin/bash
# Golden and scale tests for bin/hq: output that must not change by accident.
#
#   tests/test_golden.sh [python]   (python defaults to python3)
#
# - identity: who `hq whoami` says an agent is, and the inbox addresses that reach it, for a set of
#   configurations. A change here renames agents and strands messages sent to their old addresses.
# - build: `hq build` on the fixture HQ in tests/golden/fixture must reproduce tests/golden/expected
#   byte for byte, in any time zone.
# - timing: `hq build` on 5,000 updates must stay under BUILD_LIMIT_SECONDS.
#
# After an intended change to the output, refresh the goldens and review the diff before committing:
#
#   HQ_GOLDEN_UPDATE=1 bash tests/test_golden.sh
set -u
PY="${1:-python3}"
SRC="$(cd "$(dirname "$0")/.." && pwd -P)"
G="$SRC/tests/golden"
T="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/hqgolden.XXXXXX")" && pwd -P)"
UPDATE="${HQ_GOLDEN_UPDATE:-}"
# 0.2-0.3 s locally (Apple silicon, Python 3.9 and 3.11). The limit leaves room for slower CI runners and
# still catches a quadratic slip, which over 5,000 updates takes several seconds.
BUILD_LIMIT_SECONDS=2
PASS=0; FAIL=0
ok()   { PASS=$((PASS+1)); echo "  ok   $*"; }
bad()  { FAIL=$((FAIL+1)); echo "  FAIL $*"; }
check(){ if eval "$2"; then ok "$1"; else bad "$1"; fi; }

# hq in a clean environment: nothing from the machine running the tests (no CLAUDECODE, no ~/.config/hq)
H="$T/home"; mkdir -p "$H/.claude" "$H/.claude-work"
hqc() { env -i PATH="$PATH" HOME="$H" TMPDIR="$T" "$@"; }

# compare <label> <actual file> <golden file>: equal, or (with HQ_GOLDEN_UPDATE) refresh the golden
compare() {
  if [ -n "$UPDATE" ]; then
    mkdir -p "$(dirname "$3")" && cp "$2" "$3" && ok "$1 (golden refreshed)"
  elif diff -u "$3" "$2" > "$T/diff.out" 2>&1; then
    ok "$1"
  else
    bad "$1"; sed 's/^/      /' "$T/diff.out" | head -40
  fi
}

echo "== identity: who hq says each agent is"
mkdir -p "$T/hq-plain" "$T/hq-team/.hq"
cat > "$T/hq-team/.hq/config.json" <<'EOF'
{"surfaces": {"my-bot": "My own bot"}, "claude_accounts": {"~/.claude": "team"}}
EOF
printf 'HQ_WHO=sam\nHQ_MACHINE=desktop\nHQ_CLAUDE_ACCOUNTS="~/.claude=home"\n' > "$T/machine.env"
: > "$T/identity.txt"
ident() {  # ident <label> <env assignments...> -- <whoami args...>
  local label="$1"; shift
  local vars=()
  while [ $# -gt 0 ] && [ "$1" != "--" ]; do vars+=("$1"); shift; done
  shift
  { echo "## $label"; hqc HQ_CONFIG=/dev/null HQ_DIR="$T/hq-plain" HQ_WHO=alex HQ_MACHINE=laptop ${vars[@]+"${vars[@]}"} \
      "$PY" "$SRC/bin/hq" whoami "$@" 2>&1 | sed "s#$T#<T>#g"; echo; } >> "$T/identity.txt"
}
ident "Claude Code in ~/.claude, no account named: the claude-code fallback" CLAUDECODE=1 CLAUDE_CONFIG_DIR="$H/.claude" --
ident "Claude Code without CLAUDE_CONFIG_DIR means ~/.claude" CLAUDECODE=1 --
ident "Claude Code in ~/.claude-work" CLAUDECODE=1 CLAUDE_CONFIG_DIR="$H/.claude-work" --
ident "Claude Code in a folder named in .hq/config.json" HQ_DIR="$T/hq-team" CLAUDECODE=1 CLAUDE_CONFIG_DIR="$H/.claude" --
ident "HQ_CLAUDE_ACCOUNTS wins over .hq/config.json" HQ_DIR="$T/hq-team" HQ_CLAUDE_ACCOUNTS="~/.claude=acme" CLAUDECODE=1 CLAUDE_CONFIG_DIR="$H/.claude" --
ident "the machine file names the person, the machine and the account" HQ_CONFIG="$T/machine.env" HQ_WHO= HQ_MACHINE= CLAUDECODE=1 CLAUDE_CONFIG_DIR="$H/.claude" --
ident "the environment wins over the machine file" HQ_CONFIG="$T/machine.env" HQ_WHO=alex HQ_MACHINE= CLAUDECODE=1 CLAUDE_CONFIG_DIR="$H/.claude" --
ident "-s codex outside Claude Code" -- -s codex
ident "Codex recognised from its environment" CODEX_THREAD_ID=t-1 --
ident "Cursor recognised from its environment" CURSOR_AGENT=1 --
ident "-s wins over the environment" CLAUDECODE=1 -- -s hermes
ident "a tool added in .hq/config.json" HQ_DIR="$T/hq-team" -- -s my-bot
ident "names are slugged" HQ_WHO="Alex Smith" HQ_MACHINE="Alex's MacBook Pro" -- -s cursor
ident "no tool known" --
ident "an unknown tool" -- -s notatool
compare "identities and inbox addresses match tests/golden/identity.txt" "$T/identity.txt" "$G/identity.txt"

echo "== build: the fixture HQ renders exactly as tests/golden/expected"
VIEWS="now.md index.md machines/README.md areas/work/README.md areas/work/site.md areas/work/api.md areas/work/old-blog.md areas/home/README.md areas/home/lab.md areas/home/sensors.md"
fixture() {  # fixture <dir>: a git repo holding a copy of the fixture HQ
  mkdir -p "$1" && cp -R "$G/fixture/." "$1/" \
    && ( cd "$1" && git init -q -b main && git add -A && git -c user.email=t@e.x -c user.name=t commit -qm fixture )
}
fixture "$T/b1"; fixture "$T/b2"
out=$(hqc TZ=UTC HQ_CONFIG=/dev/null HQ_DIR="$T/b1" "$PY" "$SRC/bin/hq" build 2>&1)
check "hq build runs on the fixture" '[[ "$out" == rebuilt:* ]]'
for v in $VIEWS; do compare "$v" "$T/b1/$v" "$G/expected/$v"; done
hqc TZ=Pacific/Kiritimati HQ_CONFIG=/dev/null HQ_DIR="$T/b2" "$PY" "$SRC/bin/hq" build >/dev/null 2>&1
check "the output does not depend on the time zone" '( for v in $VIEWS; do cmp -s "$T/b1/$v" "$T/b2/$v" || exit 1; done )'
out=$(hqc TZ=UTC HQ_CONFIG=/dev/null HQ_DIR="$T/b1" "$PY" "$SRC/bin/hq" build 2>&1)
check "a second build changes nothing" '[[ "$out" == *"nothing changed"* ]]'

echo "== timing: hq build on 5,000 updates"
"$PY" - "$T/big" <<'PY'
import os, sys
root = sys.argv[1]
types = ("progress", "progress", "progress", "decision", "done", "learning", "handoff", "blocker")
tools = ("codex", "cursor", "hermes", "claude-work", "openclaw")
for a in ("work", "home"):
    os.makedirs(f"{root}/areas/{a}")
    open(f"{root}/areas/{a}/README.md", "w").write(f"---\ntitle: {a.title()}\norder: 1\n---\n# {a.title()}\n\n<!-- hq:projects -->\n<!-- /hq:projects -->\n")
    for p in range(25):
        open(f"{root}/areas/{a}/p{p:02d}.md", "w").write(f"---\ntitle: Project {p}\narea: {a}\n---\n# Project {p}\n\n<!-- hq:live -->\n<!-- /hq:live -->\n")
for i in range(5000):
    a, p = ("work", "home")[i % 2], (i // 2) % 25
    day, minute = 1 + i // 1440 % 28, i % 1440
    d = f"2026-{1 + i // 40320:02d}-{day:02d}T{minute // 60:02d}:{minute % 60:02d}:00.000+00:00"
    os.makedirs(f"{root}/updates/2026/{d[5:7]}", exist_ok=True)
    with open(f"{root}/updates/2026/{d[5:7]}/{d[:10]}-{d[11:13]}{d[14:16]}-p{p:02d}-update-{i}.md", "w") as f:
        f.write(f"---\ntype: {types[i % 8]}\narea: {a}\nproject: p{p:02d}\ntitle: Update {i}\nnext: Step {i + 1}\n"
                f"who: alex\nsurface: {tools[i % 5]}\nmachine: laptop\ndate: \"{d}\"\n---\n\nBody of update {i}.\n")
PY
TIMEFORMAT=%R
# Three builds, judged by the fastest: every build reads and renders everything again, so a slip in the code
# slows all three, while a busy CI runner slows one (a macOS runner once took 3.1 s where 0.3 to 0.8 s is usual).
secs=""; all=""
for run in 1 2 3; do
  one=$( { time hqc HQ_CONFIG=/dev/null HQ_DIR="$T/big" "$PY" "$SRC/bin/hq" build >"$T/big.out.$run" 2>&1; } 2>&1 )
  all="$all ${one}s"
  secs=$("$PY" -c "import sys; print(min(float(x) for x in sys.argv[1:] if x))" "$secs" "$one")
done
cp "$T/big.out.1" "$T/big.out"
echo "    hq build on 5,000 updates:$all, fastest ${secs}s (limit ${BUILD_LIMIT_SECONDS}s)"
check "the build wrote every view" 'grep -q "^rebuilt: .*now.md" "$T/big.out" && [ "$(ls "$T/big/updates/2026/"*/*.md | wc -l | tr -d " ")" = 5000 ]'
check "hq build on 5,000 updates stays under ${BUILD_LIMIT_SECONDS}s" '"$PY" -c "import sys; sys.exit(0 if float(sys.argv[1]) < float(sys.argv[2]) else 1)" "$secs" "$BUILD_LIMIT_SECONDS"'

echo
echo "PASS $PASS  FAIL $FAIL   (sandbox: $T)"
[ "$FAIL" -eq 0 ]
