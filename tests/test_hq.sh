#!/bin/bash
# End-to-end test of bin/hq: two "machines" sharing one bare remote.
# Usage: tests/test_hq.sh [python]   (python defaults to python3)
set -u
PY="${1:-python3}"
SRC="$(cd "$(dirname "$0")/.." && pwd -P)"
T="$(mktemp -d "${TMPDIR:-/tmp}/hqtest.XXXXXX")"
PASS=0; FAIL=0; SKIP=0
ok()   { PASS=$((PASS+1)); echo "  ok   $*"; }
bad()  { FAIL=$((FAIL+1)); echo "  FAIL $*"; }
check(){ if eval "$2"; then ok "$1"; else bad "$1"; fi; }
# hq upgrade copies tests/ into every HQ. There AGENTS.md, .hq/config.json and areas/ are the owner's, not the
# template's, so the few checks that compare against the template's own files only run in the template.
TEMPLATE=1; [ -n "$(ls "$SRC/updates" 2>/dev/null)" ] && TEMPLATE=0
tcheck(){ if [ "$TEMPLATE" = 1 ]; then check "$@"; else SKIP=$((SKIP+1)); echo "  skip $1 (template only)"; fi; }

export HQ_CONFIG=/dev/null HQ_GIT_NAME="Test" HQ_GIT_EMAIL="test@example.invalid" HQ_WHO=alex PYTHONDONTWRITEBYTECODE=1
# nothing from the shell running the tests may steer them, least of all towards a real HQ
unset CLAUDECODE CLAUDE_CODE_ENTRYPOINT CLAUDE_CONFIG_DIR HQ_SURFACE HQ_CLAUDE_ACCOUNTS HQ_SNAPSHOT_SKIP HQ_DIR HQ_MACHINE HQ_REPOS_FILE

# --- fake code repos for snapshots
mkdir -p "$T/code"
git init -q -b main "$T/code/remote-app.git" --bare
git clone -q "$T/code/remote-app.git" "$T/code/app" 2>/dev/null
( cd "$T/code/app" && git config user.email t@e.x && git config user.name t && echo a > a && git add a && git commit -qm init && git push -q origin main \
  && git checkout -qb feature/x && echo b > b && git add b && git commit -qm wip && git checkout -q main && echo dirty >> a )
git init -q -b main "$T/code/local-only" && ( cd "$T/code/local-only" && git config user.email t@e.x && git config user.name t && echo z > z && git add z && git commit -qm z )
# a company repo and a private brain: snapshots must never show them
git init -q -b main "$T/code/company" && ( cd "$T/code/company" && git config user.email t@e.x && git config user.name t && echo c > c && git add c && git commit -qm c && git remote add origin https://github.com/acme/secret.git )
git init -q -b main "$T/code/my-brain" && ( cd "$T/code/my-brain" && git config user.email t@e.x && git config user.name t && echo m > m && git add m && git commit -qm m )

# --- seed repo + bare remote
git init -q --bare -b main "$T/remote.git"
mkdir -p "$T/seed/bin" "$T/seed/areas/work"
cp "$SRC/bin/hq" "$SRC/install.sh" "$T/seed/bin/" && mv "$T/seed/bin/install.sh" "$T/seed/install.sh"; cp "$SRC/.gitattributes" "$T/seed/"
mkdir -p "$T/seed/system" "$T/seed/.hq" "$T/seed/engine" && cp "$SRC/system/snippet.md" "$T/seed/system/"
cp "$SRC/AGENTS.md" "$T/seed/" && cp "$SRC/engine/protocol.md" "$T/seed/engine/" && cp "$SRC/.hq/engine-files" "$T/seed/.hq/"
# the repo's own settings: a company repo pattern to skip, one extra tool, a Claude folder name and a login rule
cat > "$T/seed/.hq/config.json" <<EOF
{
  "snapshot_skip": "acme/*,*brain*",
  "surfaces": {"my-bot": "My own bot"},
  "claude_accounts": {"$T/home/.claude": "team"},
  "claude_login_rules": [{"contains": "@acme.test", "account": "work"}, {"contains": "", "account": "personal"}]
}
EOF
cat > "$T/seed/areas/work/README.md" <<'EOF'
---
title: Work
summary: Test area.
order: 1
---
# Work

Intro line.

<!-- hq:projects -->
<!-- /hq:projects -->

## Where things live

- nowhere
EOF
cat > "$T/seed/areas/work/app.md" <<'EOF'
---
title: The app
area: work
summary: A test app.
repo: test/remote-app
---
# The app

<!-- hq:live -->
<!-- /hq:live -->

## About

Line one about.
Line two about.
Line three about.

## Notes

Note one.
EOF
( cd "$T/seed" && git init -q -b main && git config user.email t@e.x && git config user.name t && git add -A && git commit -qm seed && git remote add origin "$T/remote.git" && git push -q origin main )
git clone -q "$T/remote.git" "$T/A"; git clone -q "$T/remote.git" "$T/B"
printf '%s\n' "$T/code/app" "$T/code/local-only" "$T/code/company" "$T/code/my-brain" > "$T/reposA"; : > "$T/reposB"
A() { HQ_DIR="$T/A" HQ_MACHINE=mba HQ_REPOS_FILE="$T/reposA" "$PY" "$T/A/bin/hq" "$@"; }
B() { HQ_DIR="$T/B" HQ_MACHINE=mmini HQ_REPOS_FILE="$T/reposB" "$PY" "$T/B/bin/hq" "$@"; }

echo "== basic log"
out=$(A log done work/app "First thing shipped" -m "Body line" -n "Do the next thing" -s claude-code 2>&1); echo "  $out"
check "A pushed" '[[ "$out" == *"pushed to GitHub"* ]]'
check "update file exists" 'ls "$T/A/updates/"*/*/*first-thing-shipped.md >/dev/null 2>&1'
check "live block has status+next" 'grep -q "\*\*Next:\*\* Do the next thing" "$T/A/areas/work/app.md"'
check "area table filled" 'grep -q "| \[The app\](app.md) | active | Do the next thing" "$T/A/areas/work/README.md"'
check "now.md generated" 'head -1 "$T/A/now.md" | grep -q "hq:generated"'
check "log line" 'grep -q "^- \[.*\] done | work/app | First thing shipped — alex-claude-code@mba" "$T/A/log.md"'
check "snapshot json for A" '[ -f "$T/A/machines/alex-mba.json" ]'
check "unpushed branch detected" 'grep -q "feature/x" "$T/A/machines/alex-mba.json"'
check "dirty detected in now.md" 'grep -q "1 uncommitted change" "$T/A/now.md"'

echo "== concurrent writes (A offline-style local commit, B pushes, A syncs)"
A log progress work/app "A local work" -m "from A" -n "next from A" -s codex --no-push >/dev/null 2>&1
B log decision work/app "B decided something" -m "from B" -s cursor >/dev/null 2>&1
out=$(A sync 2>&1); echo "  $out"
check "A sync pushed" '[[ "$out" == *"pushed to GitHub"* ]]'
B context work/app >/dev/null 2>&1
check "B sees A's update after pull" 'ls "$T/B/updates/"*/*/*a-local-work.md >/dev/null 2>&1'
check "no conflict markers anywhere" '! grep -rIl "^<<<<<<<\|^>>>>>>>" "$T/A" --exclude-dir=.git >/dev/null'
check "log has all 3 entries" '[ "$(grep -c "^- \[" "$T/A/log.md")" -ge 3 ]'
check "live block shows decision" 'grep -q "B decided something" "$T/A/areas/work/app.md"'
check "next is latest explicit (from A)" 'grep -q "\*\*Next:\*\* next from A" "$T/A/areas/work/app.md"'
check "A and B identical after both sync" 'B sync >/dev/null 2>&1; A sync >/dev/null 2>&1; B sync >/dev/null 2>&1; [ -z "$(diff -rq -x .git "$T/A" "$T/B")" ]'

echo "== hand edits on different lines merge cleanly"
( cd "$T/A" && perl -pi -e 's/Line one about./Line one about, edited on A./' areas/work/app.md ) && A save "edit about on A" areas/work/app.md -s claude-code >/dev/null 2>&1
( cd "$T/B" && git pull -q --rebase origin main 2>/dev/null; true )
B sync >/dev/null 2>&1
( cd "$T/B" && perl -pi -e 's/Note one./Note one, edited on B./' areas/work/app.md )
A log progress work/app "A again" -s claude-code >/dev/null 2>&1
out=$(B save "edit notes on B" areas/work/app.md -s codex 2>&1); echo "  $out"
check "B save pushed" '[[ "$out" == *"pushed to GitHub"* ]]'
A sync >/dev/null 2>&1
check "both hand edits present on A" 'grep -q "edited on A" "$T/A/areas/work/app.md" && grep -q "edited on B" "$T/A/areas/work/app.md"'
check "live block still filled" 'grep -q "A again" "$T/A/areas/work/app.md"'

echo "== same-line edits: real conflict is reported, nothing lost"
( cd "$T/A" && perl -pi -e 's/Line two about./Line two: A version./' areas/work/app.md ) && A save "A edits line two" areas/work/app.md -s claude-code >/dev/null 2>&1
( cd "$T/B" && perl -pi -e 's/Line two about./Line two: B version./' areas/work/app.md )
out=$(B save "B edits line two" areas/work/app.md -s codex 2>&1); echo "  $out"
check "conflict reported" '[[ "$out" == *"conflicting edit"* ]]'
check "B not stuck mid-rebase" '[ ! -d "$T/B/.git/rebase-merge" ] && [ ! -d "$T/B/.git/rebase-apply" ]'
check "B keeps its local commit" 'git -C "$T/B" log -1 --format=%s | grep -q "B edits line two"'
# resolve: B takes A's line, then syncs
( cd "$T/B" && git reset -q --hard origin/main ) ; B sync >/dev/null 2>&1

echo "== uncommitted edit that clashes with GitHub goes to the stash, never into a commit"
( cd "$T/A" && perl -pi -e 's/Line three about./Line three: A committed./' areas/work/app.md ) && A save "A edits line three" areas/work/app.md -s claude-code >/dev/null 2>&1
( cd "$T/B" && perl -pi -e 's/Line three about./Line three: B uncommitted./' areas/work/app.md )
out=$(B log progress work/app "B logs something unrelated" -s codex 2>&1); echo "  $out" | head -3
check "B's log still pushed" '[[ "$out" == *"pushed to GitHub"* ]]'
check "B's tree has no markers" '! grep -q "^<<<<<<< " "$T/B/areas/work/app.md"'
check "B's edit kept in stash" 'git -C "$T/B" stash list | grep -q autostash'
check "B file matches GitHub (A's line)" 'grep -q "Line three: A committed." "$T/B/areas/work/app.md"'
git -C "$T/B" stash drop -q

echo "== handoff and blocker"
A log handoff work/app "Continue on the mini: run the migration" -m "branch feature/x" -s claude-code >/dev/null 2>&1
check "now.md lists open handoff" 'grep -q "Open handoffs" "$T/A/now.md"'
B log progress work/app "Migration done on mini" --picked-up -s codex >/dev/null 2>&1; A sync >/dev/null 2>&1
check "handoff closed after --picked-up" '! grep -q "Open handoffs" "$T/A/now.md"'
A log blocker work/app "Waiting for API key from vendor" -s claude-code >/dev/null 2>&1
check "blocked shown" 'grep -q "Blocked or waiting" "$T/A/now.md" && grep -q "\*\*Blocked\*\*" "$T/A/areas/work/app.md"'
A log progress work/app "Key arrived" --unblocked -s claude-code >/dev/null 2>&1
check "blocker cleared" '! grep -q "\*\*Blocked\*\*" "$T/A/areas/work/app.md"'

echo "== learning, new project, set, mailbox"
A log learning work/app "Short instructions get followed" -m "Agents ignore long instruction files. Keep them short." --tags agents,instructions -s claude-code >/dev/null 2>&1
check "learning page created" '[ -f "$T/A/learnings/short-instructions-get-followed.md" ]'
check "learning in index" 'grep -q "Short instructions get followed" "$T/A/index.md"'
out=$(A log progress work/apx "typo target" -s claude-code 2>&1); check "typo suggests app" '[[ "$out" == *"Did you mean: work/app"* ]]'
A new work/site "The site" --summary "A website." --repo test/site --where mba:~/code/site -n "Design it" -s claude-code >/dev/null 2>&1
check "new project page" '[ -f "$T/A/areas/work/site.md" ] && grep -q "Design it" "$T/A/now.md"'
A set work/site summary="A better website." -s claude-code >/dev/null 2>&1
check "set summary" 'grep -q "summary: A better website." "$T/A/areas/work/site.md"'
A msg alex-hermes@mmini "Can you check the backup?" -m "Please verify last night's backup." -s claude-code >/dev/null 2>&1
out=$(B inbox -s hermes 2>&1); check "B hermes sees message" '[[ "$out" == *"Can you check the backup"* ]]'
mf=$(cd "$T/B" && ls mailbox/alex-hermes@mmini/*.md | head -1)
B ack "$mf" -m "Backup verified." -s hermes >/dev/null 2>&1; A sync >/dev/null 2>&1
check "message moved to done" '[ -f "$T/A/mailbox/alex-hermes@mmini/done/$(basename "$mf")" ]'
out=$(A inbox -s claude-code 2>&1); check "reply reaches sender" '[[ "$out" == *"Re: Can you check the backup"* ]]'

echo "== context, here, print, from-block, pending, lint, find"
out=$(A context 2>&1); check "context shows areas" '[[ "$out" == *"## Areas"* ]]'
out=$(cd "$T/code/app" && git remote set-url origin https://github.com/test/remote-app.git && HQ_DIR="$T/A" HQ_MACHINE=mba "$PY" "$T/A/bin/hq" context --here --brief --no-pull 2>&1)
check "--here maps repo to project" '[[ "$out" == *"The app (work/app)"* ]]'
out=$(cd "$T" && HQ_DIR="$T/A" HQ_MACHINE=mba "$PY" "$T/A/bin/hq" context --here --brief --no-pull 2>&1); check "--here silent elsewhere" '[ -z "$out" ]'
out=$(A log done work/app "Printed only" -m "x" --print -s codex 2>&1); check "--print writes nothing" '[[ "$out" == *"title: Printed only"* ]] && ! ls "$T/A/updates/"*/*/*printed-only.md >/dev/null 2>&1'
out=$(printf '```hq\ntype: done\nproject: work/app\ntitle: Relayed from phone\nnext: Phone next\nsurface: grok-app\nbody:\n  Line A\n  Line B\n```\n' | A log --from-block -s hermes 2>&1); echo "  $out"
check "from-block logged" 'grep -rq "relayed_by: alex-hermes@mba" "$T/A/updates/" && grep -q "Phone next" "$T/A/now.md"'
out=$(A pending 2>&1); check "pending lists updates" '[[ "$out" == *"not yet folded"* ]]'
first=$(cd "$T/A" && ls updates/*/*/*.md | head -1); A compiled "$first" -s claude-code >/dev/null 2>&1
check "compiled recorded" 'grep -q "$(basename "$first")" "$T/A/.hq/compiled"'
out=$(A lint 2>&1); echo "$out" | sed 's/^/    lint: /' | head -5
out=$(A find "migration" 2>&1); check "find hits" '[[ "$out" == *"migration"* ]]'
out=$(A whoami -s cursor 2>&1); check "whoami" '[[ "$out" == *"alex-cursor@mba"* ]]'

echo "== determinism: rebuild produces no diff"
out=$(A build 2>&1); check "build idempotent" '[[ "$out" == *"nothing changed"* ]]'
check "clean tree" '[ -z "$(git -C "$T/A" status --porcelain)" ]'
check "no conflict markers in history tip" '! git -C "$T/A" grep -q -e "^<<<<<<< " -e "^>>>>>>> " HEAD -- .'
check "remote has everything" '[ "$(git -C "$T/A" rev-list --count origin/main..main)" = "0" ]'

echo "== hq init on a fresh template copy"
export GIT_ALLOW_PROTOCOL=file  # init must only ever reach the local test remote
fresh() {  # fresh <dir> [remote]: a copy of this template as a new git repo, optionally pushed to a bare remote
  mkdir -p "$1" && ( cd "$SRC" && tar --exclude=.git -cf - . ) | ( cd "$1" && tar -xf - )
  ( cd "$1" && rm -rf updates now.md index.md log.md machines mailbox && git init -q -b main && git config user.email t@e.x \
    && git config user.name t && git add -A && git commit -qm template )
  if [ -n "${2:-}" ]; then git init -q --bare -b main "$2" && git -C "$1" remote add origin "$2" && git -C "$1" push -q origin main; fi
}
I() { HQ_DIR="$T/F" HQ_MACHINE=fresh HQ_REPOS_FILE="$T/reposB" "$PY" "$T/F/bin/hq" "$@"; }
fresh "$T/F" "$T/F-remote.git"
cat > "$T/initcheck.py" <<'PY'
import json, sys
from importlib.machinery import SourceFileLoader
from importlib.util import module_from_spec, spec_from_loader
what, root = sys.argv[1], sys.argv[2]
if what == "config":
    c = json.load(open(root + "/.hq/config.json"))
    ok = (c["engine"]["source"].endswith("/hq-for-agents.git") and c["snapshot_skip"] == "*brain*,*private*"
          and list(c)[:4] == ["surfaces", "snapshot_skip", "claude_accounts", "claude_login_rules"])
else:  # the built-in default for a new AGENTS.md equals the template's own sections
    spec = spec_from_loader("hq", SourceFileLoader("hq", root + "/bin/hq")); hq = module_from_spec(spec); spec.loader.exec_module(hq)
    text = open(root + "/AGENTS.md").read()
    ok = text.startswith(hq.AGENTS_TITLE + "\n") and text.split("<!-- /hq:protocol -->", 1)[1].lstrip("\n") == hq.DEFAULT_AGENTS_OWNER
sys.exit(0 if ok else 1)
PY
tcheck "the default AGENTS.md matches the template's own sections" '"$PY" "$T/initcheck.py" agents "$SRC"'
out=$(I init -s human 2>&1); echo "$out" | sed 's/^/    /'
tcheck "hq init sets engine.source and keeps the other keys in order" '"$PY" "$T/initcheck.py" config "$T/F"'
check "hq init builds the first views and pushes them" '[[ "$out" == *"pushed to GitHub"* ]] && [ -f "$T/F/now.md" ] && [ -f "$T/F/index.md" ] && [ "$(git -C "$T/F" rev-list --count origin/main..main)" = 0 ] && [ -z "$(git -C "$T/F" status --porcelain)" ]'
check "hq init takes no machine snapshot" '[ ! -e "$T/F/machines/alex-fresh.json" ]'
tcheck "hq init keeps the template's AGENTS.md and areas" 'diff -q "$SRC/AGENTS.md" "$T/F/AGENTS.md" >/dev/null && grep -q "^title: Work" "$T/F/areas/work/README.md"'
out=$(I log done personal/first "First update in a new HQ" -m "x" --new -s codex 2>&1); check "a fresh HQ takes its first update" '[[ "$out" == *"pushed to GitHub"* ]]'
out=$(I context 2>&1); check "context works in a fresh HQ" '[[ "$out" == *"First update in a new HQ"* || "$out" == *"personal/first"* ]]'
I msg alex-codex@fresh "Hello from init" -m "x" -s claude-code >/dev/null 2>&1
out=$(I inbox -s codex 2>&1); check "msg and inbox work in a fresh HQ" '[[ "$out" == *"Hello from init"* ]]'
out=$(I build 2>&1); check "build is idempotent in a fresh HQ" '[[ "$out" == *"nothing changed"* ]]'
out=$(I init -s human 2>&1); check "a second hq init is refused once updates exist" '[[ "$out" == *"already has updates"* ]]'
# a machine where git has no identity yet: init takes the one install.sh would pick (the gh login), or says how to set one
mkdir -p "$T/nohome" "$T/ghbin" "$T/noghbin"
printf '#!/bin/sh\nexit 1\n' > "$T/noghbin/gh"
printf '#!/bin/sh\n[ "$1 $2" = "api user" ] && echo "12345 octo Octo Cat" && exit 0\nexit 1\n' > "$T/ghbin/gh"
chmod +x "$T/noghbin/gh" "$T/ghbin/gh"
fresh "$T/N"; git -C "$T/N" config --unset user.name; git -C "$T/N" config --unset user.email; headN=$(git -C "$T/N" rev-parse HEAD)
N() { env -u HQ_GIT_NAME -u HQ_GIT_EMAIL HOME="$T/nohome" XDG_CONFIG_HOME="$T/nohome/.config" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 \
      PATH="$1:$PATH" HQ_DIR="$T/N" HQ_MACHINE=fresh "$PY" "$T/N/bin/hq" init -s human 2>&1; }
out=$(N "$T/noghbin")
check "hq init without a git identity or gh says how to set one and commits nothing" '[[ "$out" == *"git has no identity for HQ commits"*"config user.name"* ]] && [ "$(git -C "$T/N" rev-parse HEAD)" = "$headN" ] && [ -z "$(git -C "$T/N" status --porcelain)" ]'
out=$(N "$T/ghbin")
check "hq init without a git identity takes the gh login's" '[[ "$out" == *"committed locally"* ]] && [ "$(git -C "$T/N" log -1 --format="%an <%ae>")" = "Octo <12345+octo@users.noreply.github.com>" ] && [ "$(git -C "$T/N" rev-parse HEAD)" != "$headN" ]'
# a copy with no AGENTS.md and no areas, and one whose AGENTS.md lacks the protocol block; no remote
fresh "$T/G"; rm -rf "$T/G/areas" "$T/G/AGENTS.md"; git -C "$T/G" add -A; git -C "$T/G" commit -qm bare
out=$(HQ_DIR="$T/G" HQ_MACHINE=fresh "$PY" "$T/G/bin/hq" init -s human 2>&1)
check "a missing AGENTS.md and area are created" '[[ "$out" == *"committed locally"* ]] && grep -q "^## Read on need, never routinely" "$T/G/AGENTS.md" && grep -q "^## Areas" "$T/G/AGENTS.md" && [ -f "$T/G/areas/personal/README.md" ] && grep -q "Personal" "$T/G/index.md"'
fresh "$T/H"; ( cd "$T/H" && perl -0pi -e 's/<!-- hq:protocol -->.*<!-- \/hq:protocol -->\n\n//s; s/^## Areas/Custom owner line.\n\n## Areas/m' AGENTS.md && git commit -qam "no block" )
headH=$(git -C "$T/H" rev-parse HEAD)
echo "Unsaved line." >> "$T/H/AGENTS.md"
out=$(HQ_DIR="$T/H" HQ_MACHINE=fresh "$PY" "$T/H/bin/hq" init -s human 2>&1)
check "hq init refuses to commit unsaved edits to AGENTS.md" '[[ "$out" == *"unsaved edits to AGENTS.md"* ]] && [ "$(git -C "$T/H" rev-parse HEAD)" = "$headH" ] && tail -1 "$T/H/AGENTS.md" | grep -q "Unsaved line."'
git -C "$T/H" checkout -q -- AGENTS.md
perl -pi -e 's/"surfaces": \{\}/"surfaces": {"my-tool": "Mine"}/' "$T/H/.hq/config.json"
out=$(HQ_DIR="$T/H" HQ_MACHINE=fresh "$PY" "$T/H/bin/hq" init -s human 2>&1)
tcheck "hq init refuses to commit unsaved edits to .hq/config.json" '[[ "$out" == *"unsaved edits to .hq/config.json"* ]] && [ "$(git -C "$T/H" rev-parse HEAD)" = "$headH" ] && grep -q "my-tool" "$T/H/.hq/config.json"'
git -C "$T/H" checkout -q -- .hq/config.json
out=$(HQ_DIR="$T/H" HQ_MACHINE=fresh "$PY" "$T/H/bin/hq" init -s human 2>&1)
check "a missing protocol block is added after the title, owner text kept" 'sed -n 3p "$T/H/AGENTS.md" | grep -q "<!-- hq:protocol -->" && grep -q "^## Read on need, never routinely" "$T/H/AGENTS.md" && grep -q "^Custom owner line.$" "$T/H/AGENTS.md" && [ "$(grep -c "^## Areas" "$T/H/AGENTS.md")" = 1 ]'
unset GIT_ALLOW_PROTOCOL

echo "== race: 12 simultaneous updates from two machines"
B sync >/dev/null 2>&1; A sync >/dev/null 2>&1
for i in 1 2 3 4 5 6; do
  A log progress work/app "race A$i" -m a -s claude-code --anyway >"$T/raceA$i.out" 2>&1 &
  B log progress work/site "race B$i" -m b -s codex --anyway >"$T/raceB$i.out" 2>&1 &
done; wait
cat "$T"/race*.out | sed -E 's/^logged [^:]+: //' | sort | uniq -c | sed 's/^/    /'
A sync >/dev/null 2>&1; B sync >/dev/null 2>&1; A sync >/dev/null 2>&1
check "all 12 race updates on remote" '[ "$(git -C "$T/A" ls-tree -r --name-only origin/main updates | grep -c race)" = 12 ]'
check "all 12 race lines in log.md" '[ "$(git -C "$T/A" show origin/main:log.md | grep -c "| race ")" = 12 ]'
check "no markers on remote after race" '! git -C "$T/A" grep -q -e "^<<<<<<< " origin/main -- .'
check "A and B fully pushed" '[ "$(git -C "$T/A" rev-list --count origin/main..main)" = 0 ] && [ "$(git -C "$T/B" rev-list --count origin/main..main)" = 0 ]'
check "remote now.md current" 'git -C "$T/A" show origin/main:now.md | diff -q - "$T/A/now.md" >/dev/null'

echo "== a command that starts while another hq in the same clone is in the middle of a pull"
# what a pull does for a moment: it holds the lock, and a page is out of the working tree
"$PY" - "$T/B" <<'EOF' &
import fcntl, os, sys, time
root = sys.argv[1]
lock = open(os.path.join(root, ".git", "hq.lock"), "w"); fcntl.flock(lock, fcntl.LOCK_EX)
page = os.path.join(root, "areas", "work", "README.md"); os.rename(page, page + ".away")
open(os.path.join(root, ".git", "midpull"), "w").close()
time.sleep(2)
os.rename(page + ".away", page); os.remove(os.path.join(root, ".git", "midpull"))
EOF
n=0; while [ ! -e "$T/B/.git/midpull" ] && [ "$n" -lt 100 ]; do sleep 0.1; n=$((n+1)); done
out=$(B log progress work/site "Logged during a pull" -m x -s codex --anyway 2>&1); wait
check "a write waits for the pull and goes through" '[[ "$out" == *"pushed to GitHub"* ]] && git -C "$T/B" ls-tree -r --name-only origin/main updates | grep -q logged-during-a-pull'
# A read takes no lock. A page that was listed and is out of the working tree a moment later gets a second look.
out=$(HQ_DIR="$T/B" HQ_MACHINE=mmini "$PY" - "$T/B/bin/hq" <<'EOF' 2>&1
import importlib.machinery, importlib.util, sys
loader = importlib.machinery.SourceFileLoader("hq_engine", sys.argv[1])
hq = importlib.util.module_from_spec(importlib.util.spec_from_loader("hq_engine", loader)); loader.exec_module(hq)
ctx, real, away = hq.Ctx(), hq.read, {"looks": 3}
def read(p):  # the page is away for the first looks, as during a pull
    if str(p).endswith("areas/work/README.md") and away["looks"]:
        away["looks"] -= 1
        raise FileNotFoundError(2, "No such file or directory", str(p))
    return real(p)
hq.read = read
print("areas: " + ",".join(a.slug for a in hq.load_areas(ctx)))
away["looks"] = 10 ** 9  # and a page that does not come back is left out
print("without: " + ",".join(a.slug for a in hq.load_areas(ctx)) + ".")
EOF
)
check "a read looks again for a page that is away for a moment, and leaves out one that is gone" '[[ "$out" == *"areas: "*work* && "$out" == *"without: "*"."* && "$out" != *"without: "*work* && "$out" != *Traceback* ]]'

echo "== who wrote what, small updates, archived projects, private repos"
out=$(A log progress work/app "No tool given" -m x </dev/null 2>&1); check "write without a known tool is refused" '[[ "$out" == *"could not tell which tool"* ]]'
out=$(A log progress work/app "Bad tool" -m x -s notatool </dev/null 2>&1); check "unknown tool is refused" '[[ "$out" == *"unknown tool"* ]]'
check "refused writes left no update" '! ls "$T/A/updates/"*/*/*no-tool-given.md "$T/A/updates/"*/*/*bad-tool.md >/dev/null 2>&1'
out=$(CLAUDECODE=1 CLAUDE_CONFIG_DIR="$T/home/.claude-personal" A whoami </dev/null 2>&1); check "Claude account from its config folder" '[[ "$out" == *"alex-claude-personal@mba"* ]]'
out=$(CLAUDECODE=1 CLAUDE_CONFIG_DIR="$T/home/.claude" A whoami </dev/null 2>&1); check "Claude account from the repo config" '[[ "$out" == *"alex-claude-team@mba"* ]]'
out=$(CLAUDECODE=1 CLAUDE_CONFIG_DIR="$T/home/.claude" HQ_CLAUDE_ACCOUNTS="$T/home/.claude=work" A whoami </dev/null 2>&1); check "Claude account from the mapping" '[[ "$out" == *"alex-claude-work@mba"* ]]'
out=$(CLAUDECODE=1 CLAUDE_CONFIG_DIR="$T/home/.claude-personal" A log done work/site "Shipped by personal Claude" -m x </dev/null 2>&1)
check "update records the Claude account" 'grep -rq "surface: claude-personal" "$T/A/updates/" && [[ "$out" == *"as alex-claude-personal@mba"* ]]'
A log progress work/site "Small step one" -m x -s cursor >/dev/null 2>&1
out=$(A log progress work/site "Small step two" -m x -s cursor 2>&1); check "second progress within hours is refused" '[[ "$out" == *"not a work log"* ]]'
out=$(A log progress work/site "Separate milestone" -m x -s cursor --anyway 2>&1); check "--anyway lets a real milestone through" '[[ "$out" == *"pushed to GitHub"* ]]'
out=$(A log progress work/site "Another agent's step" -m x -s codex 2>&1); check "another agent is not held back" '[[ "$out" == *"pushed to GitHub"* ]]'
check "now.md shows who is doing what" 'grep -q "## Who is doing what" "$T/A/now.md" && grep -q "| alex-codex@mba | Codex |" "$T/A/now.md"'
A set work/site archived="Tracked in the company's own systems" -s claude-code >/dev/null 2>&1
check "archived project leaves the area table" '! grep -q "\[The site\](site.md)" "$T/A/areas/work/README.md"'
check "archived project listed in the index" 'grep -q "archived: Tracked in the company" "$T/A/index.md"'
out=$(A log progress work/site "After archive" -m x -s cursor --anyway 2>&1); check "logging to an archived project is refused" '[[ "$out" == *"archived in HQ"* ]]'
check "snapshot skips company repos and brains" '! grep -q "acme/secret\|my-brain\|\"company\"" "$T/A/machines/alex-mba.json" && grep -q "\"name\": \"app\"" "$T/A/machines/alex-mba.json"'
out=$(A build 2>&1); check "views still deterministic" '[[ "$out" == *"nothing changed"* ]]'

echo "== settings from the repo config, and the environment winning over it"
out=$(A whoami -s my-bot 2>&1); check "a tool added in .hq/config.json is accepted" '[[ "$out" == *"alex-my-bot@mba"* && "$out" == *"My own bot"* ]]'
out=$(A snapshot -s claude-code 2>&1); check "snapshot_skip comes from the repo config" '[[ "$out" == *"skipping acme/*, *brain*"* ]]'
out=$(HQ_SNAPSHOT_SKIP=none A snapshot -s claude-code 2>&1); check "the environment wins over the repo config" '[[ "$out" == *"skipping none"* ]]'

echo "== hq config: where each setting comes from"
cfgline() { printf '%s\n' "$1" | grep -Eq "^$2 +$3 +\($4\)$"; }
out=$(HQ_SNAPSHOT_SKIP=from-env A config 2>&1); check "config reports the environment when it wins" 'cfgline "$out" HQ_SNAPSHOT_SKIP from-env environment'
printf 'HQ_SNAPSHOT_SKIP=from-file\n' > "$T/cfg-level"
out=$(HQ_CONFIG="$T/cfg-level" A config 2>&1); check "config reports the machine file when it wins" 'cfgline "$out" HQ_SNAPSHOT_SKIP from-file "machine file"'
out=$(A config 2>&1); check "config reports the repo config when it wins" 'cfgline "$out" HQ_SNAPSHOT_SKIP "acme/\*,\*brain\*" "repo config" && cfgline "$out" surfaces my-bot "repo config"'
check "config reports a default as the default" 'cfgline "$out" HQ_SCAN_ROOTS "~" default'
printf '# my own note\nHQ_WHO=old\nMY_OWN_THING=keep me\nexport HQ_MACHINE="old box"\nHQ_WHO=duplicate\n' > "$T/cfg-set"
HQ_CONFIG="$T/cfg-set" A config set HQ_WHO newname >/dev/null 2>&1
HQ_CONFIG="$T/cfg-set" A config set HQ_MACHINE "new box" >/dev/null 2>&1
printf '# my own note\nHQ_WHO=newname\nMY_OWN_THING=keep me\nexport HQ_MACHINE="new box"\n' > "$T/cfg-want"
check "config set changes one line and keeps every other line" 'cmp -s "$T/cfg-set" "$T/cfg-want"'
HQ_CONFIG="$T/cfg-set" A config set HQ_SCAN_ROOTS "/srv/code:/srv/work dir" >/dev/null 2>&1
out=$(HQ_CONFIG="$T/cfg-set" A config 2>&1)
check "config set appends a missing key, quoted when needed" 'tail -1 "$T/cfg-set" | grep -qx "HQ_SCAN_ROOTS=\"/srv/code:/srv/work dir\"" && cfgline "$out" HQ_SCAN_ROOTS "/srv/code:/srv/work dir" "machine file"'
HQ_CONFIG="$T/cfg-set" A config unset HQ_SCAN_ROOTS >/dev/null 2>&1
check "config unset removes just that key" 'cmp -s "$T/cfg-set" "$T/cfg-want"'
qv="Jo \"JJ\" O'Brien \\ co"
HQ_CONFIG="$T/cfg-set" A config set HQ_SCAN_ROOTS "$qv" >/dev/null 2>&1
out=$(HQ_CONFIG="$T/cfg-set" A config 2>&1)
check "a value with both kinds of quotes and a backslash reads back as it was set" 'printf "%s\n" "$out" | grep -Fq "HQ_SCAN_ROOTS       $qv  (machine file)"'
HQ_CONFIG="$T/cfg-set" A config unset HQ_SCAN_ROOTS >/dev/null 2>&1
out=$(HQ_CONFIG="$T/cfg-set" A config set PATH /tmp 2>&1); check "an unknown key is refused" '[[ "$out" == *"unknown setting"* ]] && cmp -s "$T/cfg-set" "$T/cfg-want"'
check "config set creates the file and its folder" 'HQ_CONFIG="$T/new/dir/env" A config set HQ_WHO zed >/dev/null 2>&1 && grep -qx "HQ_WHO=zed" "$T/new/dir/env"'
out=$(A config set HQ_WHO x 2>&1); check "config set never writes to a machine file that is not a file" '[[ "$out" == *"not a file"* ]]'

echo "== AGENTS.md: the shared protocol block"
blk() { sed -n '/<!-- hq:protocol -->/,/<!-- \/hq:protocol -->/p' "$1"; }
check "the protocol block is filled from engine/protocol.md" 'blk "$T/A/AGENTS.md" | grep -q "^## Read on need, never routinely" && ! blk "$T/A/AGENTS.md" | grep -q "The shared HQ protocol"'
check "the block lists the tools, with the repo's own" 'blk "$T/A/AGENTS.md" | grep -q "\`codex\` · \`cursor\`" && blk "$T/A/AGENTS.md" | grep -q "\`my-bot\` (My own bot)"'
check "the owner's sections stay outside the block" '! blk "$T/A/AGENTS.md" | grep -q "^## Areas" && grep -q "^## Areas" "$T/A/AGENTS.md"'
B sync >/dev/null 2>&1; A sync >/dev/null 2>&1
( cd "$T/A" && echo "Protocol marker one." >> engine/protocol.md && perl -pi -e 's/Paid work and side projects/Paid work, edited on A/' AGENTS.md )
A save "protocol and areas on A" engine/protocol.md AGENTS.md -s claude-code >/dev/null 2>&1
check "a protocol change reaches AGENTS.md" 'blk "$T/A/AGENTS.md" | grep -q "Protocol marker one."'
( cd "$T/B" && perl -pi -e 's/Link to where things live instead\./Link to where things live instead, edited on B./' AGENTS.md )
mkdir -p "$T/other-repo" && echo "# Another repo's own AGENTS.md" > "$T/other-repo/AGENTS.md"
out=$(cd "$T/other-repo" && B save "scope on B" AGENTS.md -s codex 2>&1); echo "  $out"
check "hq save finds HQ's AGENTS.md from a repo that has its own" '[[ "$out" == *"pushed to GitHub"* ]] && grep -q "^# Another repo" "$T/other-repo/AGENTS.md"'
tcheck "owner edits from both machines merged" 'grep -q "edited on A" "$T/B/AGENTS.md" && grep -q "edited on B" "$T/B/AGENTS.md"'
check "the block came back once, from the new protocol" '[ "$(grep -c "^## Read on need, never routinely" "$T/B/AGENTS.md")" = 1 ] && blk "$T/B/AGENTS.md" | grep -q "Protocol marker one."'
A sync >/dev/null 2>&1
check "A and B agree on AGENTS.md" 'diff -q "$T/A/AGENTS.md" "$T/B/AGENTS.md" >/dev/null'
( cd "$T/A" && perl -pi -e 's/^## Read on need, never routinely$/## Read on need (hand edit)/' AGENTS.md ); A build >/dev/null 2>&1
check "a hand edit inside the block is overwritten by the next build" 'grep -q "^## Read on need, never routinely$" "$T/A/AGENTS.md" && [ -z "$(git -C "$T/A" status --porcelain AGENTS.md)" ]'

echo "== install.sh in a fresh home"
H="$T/ihome"; mkdir -p "$H/.codex" "$H/.claude"
echo '{}' > "$H/.claude/settings.json"; echo '{"oauthAccount": {"emailAddress": "dev@acme.test"}}' > "$H/.claude.json"
inst() { HOME="$H" HQ_CONFIG="$H/.config/hq/env" PATH="$H/.local/bin:$PATH" bash "$T/A/install.sh" --who alex --machine box "$@" >"$T/install.out" 2>&1; }
inst; rc=$?
check "install.sh runs" '[ "$rc" = 0 ]'
check "install.sh writes the machine identity" 'grep -q "^HQ_WHO=alex$" "$H/.config/hq/env" && grep -q "^HQ_MACHINE=box$" "$H/.config/hq/env"'
check "a Claude login rule names the account" 'grep -q "HQ_CLAUDE_ACCOUNTS=\"~/.claude=work\"" "$H/.config/hq/env"'
check "install.sh adds the HQ section to Codex" 'grep -q "hq:begin" "$H/.codex/AGENTS.md" && grep -q "progress store" "$H/.codex/AGENTS.md"'
check "install.sh links hq" '[ -L "$H/.local/bin/hq" ]'
check "the check install.sh ends with comes after the first sync, and asks for nothing" '! grep -q "^FIX" "$T/install.out" && grep -q "^ok   repo list for snapshots" "$T/install.out" && grep -q "^doctor: all good$" "$T/install.out"'
check "by hand: the skill for the tools that lack it, and nothing for a tool this machine does not have" 'grep -q "^  Skills: install the hq skill for Claude Code (~/.claude), Codex " "$T/install.out" && grep -q "^  Codex, the first time it runs hq: approve" "$T/install.out" && ! grep -q "^  Cursor" "$T/install.out"'
echo "HQ_SNAPSHOT_SKIP=mine/*" >> "$H/.config/hq/env"
inst --no-tools
check "a rerun keeps lines it does not manage" 'grep -q "^HQ_SNAPSHOT_SKIP=mine/\*$" "$H/.config/hq/env" && [ "$(grep -c "^HQ_WHO=" "$H/.config/hq/env")" = 1 ]'
qname="John \"Johnny\" O'Brien"
HQ_CONFIG="$H/.config/hq/env" A config set HQ_GIT_NAME "$qname" >/dev/null 2>&1
HQ_CONFIG="$H/.config/hq/env" A config set HQ_GIT_EMAIL j@example.invalid >/dev/null 2>&1
cp "$H/.config/hq/env" "$T/env-quotes"
inst --no-tools; rc=$?
check "a git name with both kinds of quotes survives install.sh" '[ "$rc" = 0 ] && cmp -s "$H/.config/hq/env" "$T/env-quotes"'
inst --uninstall
check "--uninstall removes the HQ section and the link" '! grep -q "hq:begin" "$H/.codex/AGENTS.md" 2>/dev/null && [ ! -e "$H/.local/bin/hq" ]'

echo "== install.sh leaves instruction files that are not its own alone"
H="$T/ihome2"; mkdir -p "$H/.claude" "$H/.claude-work" "$H/.claude-rel" "$H/.codex" "$H/.gemini" "$H/.hermes" "$T/shared"
for d in .claude .claude-work .claude-rel; do echo '{}' > "$H/$d/settings.json"; done
echo "# My rules" > "$H/.claude/CLAUDE.md"
echo "@~/.claude/CLAUDE.md" > "$H/.claude-work/CLAUDE.md"                                    # gets the section through an import
printf 'Mail me@example.invalid\n\n@../.claude-work/CLAUDE.md\n' > "$H/.claude-rel/CLAUDE.md" # and through an import of an import
echo "# Rules other agents share" > "$T/shared/AGENTS.md"; ln -s "$T/shared/AGENTS.md" "$H/.codex/AGENTS.md"
printf '%s\n' "<!-- hq:begin (managed by HQ's install.sh; an older text) -->" "old text" "<!-- hq:end -->" > "$T/shared/GEMINI.md"
ln -s "$T/shared/GEMINI.md" "$H/.gemini/GEMINI.md"                                           # a link an earlier install wrote through
printf '%s\n' "# Soul" "" "<!-- hq:begin -->" "HQ in my own words" "<!-- hq:end -->" "" "## After it" > "$H/.hermes/SOUL.md"
for f in .claude-work/CLAUDE.md .claude-rel/CLAUDE.md .hermes/SOUL.md; do cp "$H/$f" "$T/$(echo "$f" | tr / _).before"; done
same() { cmp -s "$H/$1" "$T/$(echo "$1" | tr / _).before"; }
doc() { HOME="$H" HQ_CONFIG="$H/.config/hq/env" PATH="$H/.local/bin:$PATH" "$PY" "$T/A/bin/hq" doctor 2>&1; }
inst; rc=$?
check "install.sh runs next to files that are not its own" '[ "$rc" = 0 ] && grep -q "hq:begin (managed by" "$H/.claude/CLAUDE.md"'
check "a linked instruction file is not written through, and install.sh says so" '[ -L "$H/.codex/AGENTS.md" ] && [ "$(cat "$T/shared/AGENTS.md")" = "# Rules other agents share" ] && grep -q "left .*/.codex/AGENTS.md alone: it is a link to" "$T/install.out"'
check "a section install.sh wrote through a link earlier is still updated" '[ -L "$H/.gemini/GEMINI.md" ] && grep -q "progress store" "$T/shared/GEMINI.md" && ! grep -q "old text" "$T/shared/GEMINI.md"'
check "an HQ section someone else wrote stays exactly as it is" 'same .hermes/SOUL.md'
check "a CLAUDE.md that imports the section does not get it twice" 'same .claude-work/CLAUDE.md && same .claude-rel/CLAUDE.md'
out=$(doc)
check "doctor accepts an imported section and someone's own" '[[ "$out" == *"ok   Claude Code (~/.claude-work) knows about HQ"* && "$out" == *"ok   Claude Code (~/.claude-rel) knows about HQ"* && "$out" == *"ok   Hermes knows about HQ"* ]]'
check "doctor names a link without the section, without failing on it" '[[ "$out" == *"--   Codex: ~/.codex/AGENTS.md is a link to"* && "$out" != *"FIX  Codex"* ]]'
mv "$H/.claude/CLAUDE.md" "$T/claude.md"; echo "# My rules" > "$H/.claude/CLAUDE.md"; out=$(doc)
check "doctor still fails when the section is missing, or the imported file lacks it" '[[ "$out" == *"FIX  Claude Code (~/.claude) knows about HQ"* && "$out" == *"FIX  Claude Code (~/.claude-work) knows about HQ"* ]]'
printf '%s\n' '```' "@$T/claude.md" '```' '- in a list:' '  ```' "  @$T/claude.md" '  ```' 'and `@'"$T/claude.md"'` or `see @'"$T/claude.md"' there` in code' "<!-- off for now: @$T/claude.md -->" > "$H/.claude/CLAUDE.md"; out=$(doc)
check "an @path inside code or a comment is not an import" '[[ "$out" == *"FIX  Claude Code (~/.claude) knows about HQ"* ]]'
cp "$T/claude.md" "$T/my rules.md"; printf '%s\n' "a \`stray backtick" "@$T/my\\ rules.md" > "$H/.claude/CLAUDE.md"; out=$(doc)
check "an import with an escaped space is followed" '[[ "$out" == *"ok   Claude Code (~/.claude) knows about HQ"* ]]'
for n in 1 2 3; do echo "@hop$((n+1)).md" > "$T/hop$n.md"; done; cp "$T/claude.md" "$T/hop4.md"; cp "$T/claude.md" "$T/hop5.md"
echo "@$T/hop1.md" > "$H/.claude/CLAUDE.md"; out=$(doc); echo "@hop5.md" > "$T/hop4.md"; out2=$(doc)
check "imports count up to four hops deep, as in Claude Code" '[[ "$out" == *"ok   Claude Code (~/.claude) knows about HQ"* && "$out2" == *"FIX  Claude Code (~/.claude) knows about HQ"* ]]'
mv "$T/claude.md" "$H/.claude/CLAUDE.md"
printf '@~/.claude/CLAUDE.md\n\n\n' > "$H/.claude-work/CLAUDE.md"; cp "$H/.claude-work/CLAUDE.md" "$T/.claude-work_CLAUDE.md.before"
inst --uninstall
check "--uninstall removes only what install.sh wrote" '[ "$(cat "$H/.claude/CLAUDE.md")" = "# My rules" ] && same .hermes/SOUL.md && same .claude-work/CLAUDE.md && [ -L "$H/.gemini/GEMINI.md" ] && ! grep -q "hq:begin" "$T/shared/GEMINI.md"'

echo "== another program that is also called hq"
# Another tool ships a command with the same name. install.sh never replaces it, uses this HQ's own engine for
# its check and first sync, and both install.sh and doctor say which program answers to `hq`. A link is only
# replaced or removed when it is known to be HQ's: its target is an HQ engine, or the clone this machine used before.
H="$T/ihome3"; mkdir -p "$H/.local/bin" "$H/other/bin" "$H/pkg/bin" "$H/early"
other() { printf '#!/bin/sh\necho "the other hq"\n' > "$1"; chmod +x "$1"; }
relink() { rm -f "$H/.local/bin/hq"; ln -s "$1" "$H/.local/bin/hq"; }
other "$H/.local/bin/hq"                                                      # a program where install.sh links
inst --no-tools; rc=$?
check "install.sh leaves a program called hq alone, and says so" '[ "$rc" = 0 ] && [ ! -L "$H/.local/bin/hq" ] && grep -q "the other hq" "$H/.local/bin/hq" && grep -q "NOT LINKED: .*/.local/bin/hq is another program" "$T/install.out"'
check "its check and first sync run this HQ, not the other program" '! grep -q "^the other hq$" "$T/install.out" && grep -q "HQ clone at" "$T/install.out"'
out=$(doc)
check "doctor names the program that answers to hq" '[[ "$out" == *"FIX  \`hq\` on PATH is another program ($H/.local/bin/hq)"* && "$out" == *"this HQ is $(cd "$T/A" && pwd -P)/bin/hq"* ]]'
other "$H/early/hq"
early() { HOME="$H" HQ_CONFIG="$H/.config/hq/env" PATH="$H/early:$H/.local/bin:$PATH" "$@" 2>&1; }
early bash "$T/A/install.sh" --who alex --machine box --no-tools > "$T/install.out"
check "with a third hq earlier on PATH, install.sh names the one that answers" 'grep -q "NOT LINKED" "$T/install.out" && grep -q "NOTE: on PATH, hq is $H/early/hq and not this HQ" "$T/install.out"'
out=$(early "$PY" "$T/A/bin/hq" doctor)
check "with two other programs called hq, doctor does not send you to a rerun that cannot link" '[[ "$out" == *"so install.sh cannot link there: link $(cd "$T/A" && pwd -P)/bin/hq into a folder before ~/early on PATH. "* ]]'
mv "$H/.local/bin/hq" "$H/.local/bin/hq.kept"; ln -s "$H/early/hq" "$H/.local/bin/hq"   # where install.sh links: a link to the earlier one
out=$(early "$PY" "$T/A/bin/hq" doctor)
check "doctor does not send you to a rerun when a link to that program would still be in the way" '[[ "$out" == *"so install.sh cannot link there"* && "$out" != *"rerun"* ]]'
rm "$H/.local/bin/hq"; mv "$H/.local/bin/hq.kept" "$H/.local/bin/hq"
rm "$H/early/hq"
# ~/.local/bin is not on PATH and no other hq is: doctor must not advise linking over the program that sits there
nohq="$(printf '%s' "$PATH" | tr ':' '\n' | while read -r d; do [ -x "$d/hq" ] || printf '%s:' "$d"; done)"
out=$(HOME="$H" HQ_CONFIG="$H/.config/hq/env" PATH="${nohq%:}" "$(command -v "$PY")" "$T/A/bin/hq" doctor 2>&1)
check "doctor does not advise linking over another program" '[[ "$out" == *"FIX  \`hq\` on PATH (not found)"* && "$out" == *"is another program, so leave it"* && "$out" != *"ln -sf"* ]]'
inst --uninstall
check "--uninstall leaves the other program" '[ -f "$H/.local/bin/hq" ] && [ ! -L "$H/.local/bin/hq" ]'
other "$H/other/bin/hq.js"; relink "$H/other/bin/hq.js"                        # linked in, as a package manager does
inst --no-tools
check "a link to another program is not replaced" '[ "$(readlink "$H/.local/bin/hq")" = "$H/other/bin/hq.js" ] && grep -q "NOT LINKED" "$T/install.out"'
inst --uninstall
check "--uninstall leaves a link to another program" '[ "$(readlink "$H/.local/bin/hq")" = "$H/other/bin/hq.js" ]'
other "$H/pkg/bin/hq"; echo "# another tool's installer" > "$H/pkg/install.sh"; relink "$H/pkg/bin/hq"   # laid out like an HQ clone
inst --no-tools; inst --uninstall
check "another program laid out like an HQ clone is not replaced or removed" '[ "$(readlink "$H/.local/bin/hq")" = "$H/pkg/bin/hq" ]'
relink "$T/nowhere/bin/hq"                                                     # dangling, and not a clone this machine knew
inst --no-tools; inst --uninstall
check "a dangling link that was never this machine's HQ is not replaced or removed" '[ "$(readlink "$H/.local/bin/hq")" = "$T/nowhere/bin/hq" ]'
perl -pi -e 's|^HQ_DIR=.*|HQ_DIR="'"$T"'/moved-away"|' "$H/.config/hq/env"; relink "$T/moved-away/bin/hq"   # the clone this machine used, since moved
inst --no-tools
check "a link to the clone this machine used before is replaced once that clone is gone" '[ "$H/.local/bin/hq" -ef "$T/A/bin/hq" ] && grep -q "^  linked .*/.local/bin/hq" "$T/install.out"'
relink "$T/B/bin/hq"                                                           # another HQ clone that is still there
inst --uninstall
check "--uninstall leaves a link to another HQ clone" '[ "$H/.local/bin/hq" -ef "$T/B/bin/hq" ]'
inst --no-tools
check "install.sh takes over a link to another HQ clone" '[ "$H/.local/bin/hq" -ef "$T/A/bin/hq" ]'
other "$H/early/hq"                                                           # earlier on PATH than the link
early bash "$T/A/install.sh" --who alex --machine box --no-tools > "$T/install.out"
check "install.sh says when another hq comes first on PATH" '[ -L "$H/.local/bin/hq" ] && grep -q "NOTE: on PATH, hq is $H/early/hq and not this HQ" "$T/install.out"'
out=$(early "$PY" "$T/A/bin/hq" doctor)
check "doctor says which folder to move ahead on PATH" '[[ "$out" == *"FIX  \`hq\` on PATH is another program ($H/early/hq)"* && "$out" == *"put ~/.local/bin before ~/early on PATH"* ]]'
rm "$H/early/hq"; out=$(doc)
check "doctor is content once this HQ answers to hq" '[[ "$out" == *"ok   \`hq\` on PATH ($H/.local/bin/hq)"* ]]'
out=$(HOME="$H" HQ_CONFIG="$H/.config/hq/env" PATH="$H/.local/bin:$PATH" "$PY" "$T/B/bin/hq" doctor 2>&1)   # another clone's engine, this machine's HQ
check "doctor judges PATH by the HQ this machine is set up for, whichever clone runs it" '[[ "$out" == *"ok   \`hq\` on PATH ($H/.local/bin/hq)"* ]]'
inst --uninstall
check "--uninstall removes this HQ's own link" '[ ! -e "$H/.local/bin/hq" ] && [ ! -L "$H/.local/bin/hq" ]'

echo "== install.sh syncs only to a remote it knows is private"
check "a remote on this machine counts as private: the first sync ran" '[ -f "$T/A/machines/alex-box.json" ]'
# fakes: launchctl only records (a real one would load a job for the user running the tests), and gh
# answers PUBLIC for one repo and fails for everything else. GIT_ALLOW_PROTOCOL=file keeps git off the network.
mkdir -p "$T/fakebin"
printf '#!/bin/sh\necho "$*" >> "%s/launchctl.calls"\n' "$T" > "$T/fakebin/launchctl"
printf '#!/bin/sh\ncase "$*" in *"repo view acme/public-hq"*) echo PUBLIC ;; *) exit 1 ;; esac\n' > "$T/fakebin/gh"
chmod +x "$T/fakebin/launchctl" "$T/fakebin/gh"
pinst() {  # pinst <clone> <origin url> <home> [install.sh args]: install from a clone whose origin is not on this machine
  git clone -q "$T/remote.git" "$1" && git -C "$1" remote set-url origin "$2"; mkdir -p "$3"
  local c="$1" h="$3"; shift 3
  HOME="$h" HQ_CONFIG="$h/.config/hq/env" PATH="$T/fakebin:$h/.local/bin:$PATH" GIT_ALLOW_PROTOCOL=file \
    bash "$c/install.sh" --who alex --machine pub --no-tools "$@" </dev/null >"$T/pinst.out" 2>&1
}
pinst "$T/U" "https://git.example.invalid/acme/hq.git" "$T/uhome" --sync 5; rc=$?
check "an unchecked remote: install.sh still finishes" '[ "$rc" = 0 ]'
check "an unchecked remote is not synced" 'grep -q "NOT SYNCED: could not check" "$T/pinst.out" && [ -z "$(ls "$T/U/machines/" 2>/dev/null | grep pub)" ]'
check "an unchecked remote gets no sync job" 'grep -q "NO SYNC JOB" "$T/pinst.out" && [ ! -e "$T/uhome/Library/LaunchAgents/local.hq.sync.plist" ] && [ ! -e "$T/launchctl.calls" ]'
mkdir -p "$T/u2home/.local/bin"; printf '#!/bin/sh\necho "the other hq"\n' > "$T/u2home/.local/bin/hq"; chmod +x "$T/u2home/.local/bin/hq"
pinst "$T/U2" "https://git.example.invalid/acme/hq.git" "$T/u2home"
check "with another hq in the way, the sync to run by hand names this clone" 'grep -q "or run $(cd "$T/U2" && pwd -P)/bin/hq sync yourself" "$T/pinst.out" && ! grep -q "^the other hq$" "$T/pinst.out"'
check "without one in the way, it stays plain hq sync" 'HOME="$T/uhome" PATH="$T/uhome/.local/bin:$PATH" bash "$T/U/install.sh" --who alex --machine pub --no-tools </dev/null 2>&1 | grep -q "or run hq sync yourself"'
mkdir -p "$T/phome/Library/LaunchAgents" && echo old > "$T/phome/Library/LaunchAgents/local.hq.sync.plist"
pinst "$T/P" "https://github.com/acme/public-hq.git" "$T/phome" --sync 5; rc=$?
check "a public remote is not synced" '[ "$rc" = 0 ] && grep -q "NOT SYNCED: .* is a public repo" "$T/pinst.out" && [ -z "$(ls "$T/P/machines/" 2>/dev/null | grep pub)" ]'
check "a public remote loses an old sync job" '[ ! -e "$T/phome/Library/LaunchAgents/local.hq.sync.plist" ] && grep -q "^bootout" "$T/launchctl.calls" && ! grep -q "^bootstrap" "$T/launchctl.calls"'

echo "== a first check asks only for what needs a person"
D="$T/dhome"; mkdir -p "$D/.claude/skills/hq"; echo '{}' > "$D/.claude/settings.json"; : > "$D/.claude/skills/hq/SKILL.md"
dinst() { HOME="$D" HQ_CONFIG="$D/.config/hq/env" PATH="$D/.local/bin:$PATH" bash "$T/A/install.sh" --who alex --machine dbox "$@" >"$T/dinst.out" 2>&1; }
ddoc() { HOME="$D" HQ_CONFIG="$D/.config/hq/env" PATH="$D/.local/bin:$PATH" "$PY" "$T/A/bin/hq" doctor 2>&1; }
dinst; rc=$?
check "one Claude Code account needs no name" '[ "$rc" = 0 ] && grep -q "^ok   Claude Code (~/.claude) writes as claude-code$" "$T/dinst.out" && ! grep -q "^FIX" "$T/dinst.out" && grep -q "^doctor: all good$" "$T/dinst.out"'
check "with nothing left by hand, install.sh does not say there is" '! grep -q "^By hand" "$T/dinst.out"'
mkdir -p "$D/.claude-two"; echo '{}' > "$D/.claude-two/settings.json"; out=$(ddoc); rm -r "$D/.claude-two"
check "with two accounts, the one without a name still needs one" '[[ "$out" == *"FIX  Claude Code (~/.claude) writes as claude-code"* && "$out" == *"ok   Claude Code (~/.claude-two) writes as claude-two"* ]]'
mkdir -p "$T/elsewhere"; out=$(HQ_CLAUDE_ACCOUNTS="$T/elsewhere=other" ddoc)
check "an account named in the config counts as the second one, wherever its folder is" '[[ "$out" == *"FIX  Claude Code (~/.claude) writes as claude-code"* ]]'
HQ_CLAUDE_ACCOUNTS="$T/elsewhere=other" dinst; E="$(cd "$T/elsewhere" && pwd -P)"
check "the skill is asked for in an account folder named in the config too" '[[ "$out" == *"--   hq skill for Claude Code ($E): not installed"* ]] && grep -q "^  Skills: install the hq skill for Claude Code ($E) " "$T/dinst.out"'
mkdir -p "$T/elsewhere/skills/hq"; : > "$T/elsewhere/skills/hq/SKILL.md"; out=$(HQ_CLAUDE_ACCOUNTS="$T/elsewhere=other" ddoc)
check "and found there once it is installed" '[[ "$out" == *"ok   hq skill for Claude Code ($E)"* ]]'
git -C "$T/A" config --local --unset merge.hq.driver; rm "$D/.config/hq/repos"; out=$(ddoc); rc=$?
check "what the next hq command sets up by itself is information, not something to fix" '[ "$rc" = 0 ] && [[ "$out" == *"--   merge driver for generated blocks: "* && "$out" == *"--   repo list for snapshots: "* && "$out" != *FIX* && "$out" == *"doctor: all good"* ]]'
# a git that cannot get through to the remote, with the words in GIT_SAYS
mkdir -p "$T/gitsays"; printf '%s\n' '#!/bin/sh' 'for a in "$@"; do case "$a" in ls-remote|pull|push|fetch) echo "$GIT_SAYS" >&2; exit 128 ;; esac; done' "exec \"$(command -v git)\" \"\$@\"" > "$T/gitsays/git"; chmod +x "$T/gitsays/git"
nologin="fatal: could not read Username for 'https://github.com': terminal prompts disabled"
out=$(GIT_SAYS="$nologin" PATH="$T/gitsays:$PATH" A log progress work/app "Logged where git has no login" -m x -s cursor --anyway 2>&1)
check "missing HTTPS login: log explains how to sign in before configuring git" '[[ "$out" == *"git has no working login"*"gh auth login"*"gh auth setup-git"* && "$out" != *"offline"* ]]'
out=$(GIT_SAYS="$nologin" PATH="$T/gitsays:$PATH" ddoc)
check "doctor gives the same HTTPS steps in order" '[[ "$out" == *"FIX  GitHub reachable with these credentials"*"gh auth login"*"gh auth setup-git"* ]]'
out=$(GIT_SAYS="fatal: unable to access 'https://github.com/a/b.git/': Could not resolve host: github.com" PATH="$T/gitsays:$PATH" A log progress work/app "Logged offline" -m x -s cursor --anyway 2>&1)
check "a machine that is offline is still told that" '[[ "$out" == *"offline or sandboxed"* && "$out" != *"login"* ]]'
nokey="git@github.com: Permission denied (publickey).
fatal: Could not read from remote repository."
out=$(GIT_SAYS="$nokey" PATH="$T/gitsays:$PATH" A log progress work/app "Logged where the SSH key is not accepted" -m x -s cursor --anyway 2>&1); out2=$(GIT_SAYS="$nokey" PATH="$T/gitsays:$PATH" ddoc)
check "an SSH key GitHub does not accept: hq says that, with a fix for SSH" '[[ "$out" == *"did not accept this machine'"'"'s SSH key"* && "$out" != *"offline"* && "$out" != *"gh auth setup-git"* && "$out2" == *"-> GitHub did not accept this machine'"'"'s SSH key"* ]]'
out=$(A sync 2>&1); check "the updates go up once git gets through" '[[ "$out" == *"pushed to GitHub"* ]] && [ "$(git -C "$T/A" rev-list --count origin/main..main)" = 0 ]'
# Reading the remote works. Only the push is refused.
mkdir -p "$T/readonly"
printf '%s\n' '#!/bin/sh' 'for a in "$@"; do if [ "$a" = push ]; then echo "$GIT_SAYS" >&2; exit 128; fi; done' "exec \"$(command -v git)\" \"\$@\"" > "$T/readonly/git"
chmod +x "$T/readonly/git"
for refusal in "remote: Write access to repository not granted.
fatal: unable to access 'https://private-url.invalid/demo.git/': The requested URL returned error: 403" \
               "ERROR: Permission to private-url.invalid/demo.git denied to alex.
fatal: Could not read from remote repository."; do
  out=$(GIT_SAYS="$refusal" PATH="$T/readonly:$PATH" A log progress work/app "Logged with read access" -m x -s cursor --anyway 2>&1)
  check "log explains a refused push without printing the remote" '[[ "$out" == *"committed locally"*"write access"*"token"*"hq sync"* && "$out" != *"offline"* && "$out" != *"private-url"* ]]'
  out=$(GIT_SAYS="$refusal" PATH="$T/readonly:$PATH" A sync 2>&1)
  check "sync reports the same refusal and leaves the update local" '[[ "$out" == *"write access"*"hq sync"* && "$out" != *"offline"* && "$out" != *"private-url"* ]] && [ "$(git -C "$T/A" rev-list --count origin/main..main)" -gt 0 ]'
done
out=$(GIT_SAYS="fatal: unable to access remote: The requested URL returned error: 403" PATH="$T/readonly:$PATH" A sync 2>&1)
check "an HTTP status alone does not establish a write refusal" '[[ "$out" != *"write access"* ]]'
out=$(A sync 2>&1)
check "sync delivers the saved updates once write access returns" '[[ "$out" == *"pushed to GitHub"* ]] && [ "$(git -C "$T/A" rev-list --count origin/main..main)" = 0 ]'
tty_run() {  # run a command with a terminal as its stdin; exit 3 where there is no terminal to be had
  "$PY" - "$@" <<'EOF'
import os, pty, select, sys
try:
    pid, fd = pty.fork()
except OSError:
    sys.exit(3)
if pid == 0:
    os.execvp(sys.argv[1], sys.argv[1:])
out = b""
while True:
    if not select.select([fd], [], [], 30)[0]:
        os.kill(pid, 9)
        break
    try:
        data = os.read(fd, 4096)
    except OSError:
        break
    if not data:
        break
    out += data
os.waitpid(pid, 0)
sys.stdout.write(out.decode("utf-8", "replace").replace("\r\n", "\n"))
EOF
}
if out=$(HQ_DIR="$T/A" HQ_MACHINE=mba tty_run "$PY" "$T/A/bin/hq" whoami 2>&1); then
  check "typed at a terminal, whoami says a person is writing" '[[ "$out" == *"agent    alex-human@mba"* && "$out" == *"surface  human (a person, by hand)"* ]]'
else SKIP=$((SKIP+1)); echo "  skip whoami at a terminal (no terminal to be had here)"; fi

echo "== setup.sh: one command per machine"
if [ "$TEMPLATE" = 1 ]; then
# stand-ins: gh serves bare repos from a folder (a file named PUBLIC in one makes it public), claude records its
# calls and "installs" the plugin into the config folder it was given; a file named market-taken in a config folder
# means that account already has a marketplace called hq-for-agents
G="$T/gh"; mkdir -p "$G/bin" "$G/tpl"
( cd "$SRC" && tar --exclude=.git -cf - . ) | ( cd "$G/tpl" && tar -xf - )
( cd "$G/tpl" && git init -q -b main && git config user.email t@e.x && git config user.name t && git add -A && git commit -qm template )
mkdir -p "$G/Walliiee" && git clone -q --bare "$G/tpl" "$G/Walliiee/hq-for-agents.git"
cat > "$G/bin/gh" <<'EOF'
#!/bin/sh
root="$FAKE_GH"; echo "$*" >> "$root/calls"
case "$1 $2" in
  "auth status") [ -f "$root/loggedin" ] && [ ! -f "$root/stale-account" ] ;;   # as gh: fails when any account's login is stale
  "api user") [ -f "$root/loggedin" ] || exit 1; case "$*" in *--jq*) echo "1 alex Alex" ;; *) echo alex ;; esac ;;
  "repo view") [ -d "$root/$3.git" ] || exit 1; if [ -f "$root/$3.git/PUBLIC" ]; then echo PUBLIC; else echo PRIVATE; fi ;;
  "repo create") r="$3"; t=""; while [ $# -gt 0 ]; do [ "$1" != --template ] || t="$2"; shift; done
                 mkdir -p "$(dirname "$root/$r.git")" && git clone -q --bare "$root/$t.git" "$root/$r.git" ;;
  "repo clone") git clone -q "$root/$3.git" "$4" && { [ ! -f "$root/git-no-login" ] || git -C "$4" config remote.origin.url "$root/no-login.git"; } ;;
  api\ repos/*) p="${2#repos/}"; git --git-dir="$root/${p%%/contents/*}.git" cat-file -e "HEAD:${p#*/contents/}" 2>/dev/null ;;
  *) exit 1 ;;
esac
EOF
cat > "$G/bin/claude" <<'EOF'
#!/bin/sh
echo "${CLAUDE_CONFIG_DIR:-default} $*" >> "$FAKE_GH/claude.calls"
case "$*" in "plugin install hq@hq-for-agents")
  d="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins/cache/hq-for-agents/hq/skills/hq"; mkdir -p "$d" && : > "$d/SKILL.md" ;;
  "plugin marketplace list --json") if [ -f "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/market-taken" ]; then echo '[{"name": "hq-for-agents"}]'; else echo '[]'; fi ;;
esac   # as the real one: adding a marketplace whose name is taken succeeds, and points it at the new source
EOF
chmod +x "$G/bin/gh" "$G/bin/claude"
setup() {  # setup <home> [setup.sh args]
  local h="$1"; shift; mkdir -p "$h"
  HOME="$h" HQ_CONFIG="$h/.config/hq/env" FAKE_GH="$G" HQ_SURFACE=human PATH="$G/bin:$h/.local/bin:$PATH" GIT_ALLOW_PROTOCOL=file \
    bash "$SRC/setup.sh" --who alex "$@" </dev/null >"$T/setup.out" 2>&1
}
setup "$T/s0" --machine one; rc=$?
check "setup.sh stops when gh is not logged in, before it changes anything" '[ "$rc" = 1 ] && grep -q "gh is not logged in" "$T/setup.out" && [ ! -e "$T/s0/hq" ] && [ ! -e "$T/s0/.config" ] && [ ! -d "$G/alex" ]'
: > "$G/loggedin"
mkdir -p "$T/s1/.codex" "$T/s1/.hermes/skills/hq" "$T/s1/.claude" "$T/s1/.claude-work"
for d in .claude .claude-work; do echo '{}' > "$T/s1/$d/settings.json"; done; echo mine > "$T/s1/.hermes/skills/hq/SKILL.md"
: > "$T/s1/.claude-work/market-taken"
CLAUDE_CONFIG_DIR="$T/s1/.claude-work" setup "$T/s1" --machine one; rc=$?   # run from a shell that is set to the second account
check "first machine: a private copy of the template is created and cloned to ~/hq" '[ "$rc" = 0 ] && [ -d "$G/alex/hq.git" ] && [ -f "$T/s1/hq/bin/hq" ] && grep -q "^repo create alex/hq --private --template Walliiee/hq-for-agents$" "$G/calls"'
check "first machine: hq init ran as this machine and reached the repo" 'git --git-dir="$G/alex/hq.git" log --format=%s | grep -q "^hq: init (alex-human@one)$"'
check "first machine: install.sh connected it" 'grep -q "^HQ_MACHINE=one$" "$T/s1/.config/hq/env" && [ "$T/s1/.local/bin/hq" -ef "$T/s1/hq/bin/hq" ] && grep -q "hq:begin" "$T/s1/.codex/AGENTS.md"'
check "no word about an older engine when the HQ has this one" '! grep -q "older than this setup.sh" "$T/setup.out"'
check "the check install.sh ends with already sees the skills setup.sh installed" 'grep -q "^ok   hq skill for Codex" "$T/setup.out" && grep -q "^ok   hq skill for Claude Code (~/.claude)" "$T/setup.out"'
check "install.sh does not ask for a skill that setup.sh has installed" '! grep -q "Skills:" "$T/setup.out"'
check "the skill is linked for Codex, and a skill that is already there is left alone" '[ "$T/s1/.codex/skills/hq" -ef "$T/s1/hq/skills/hq" ] && [ ! -L "$T/s1/.hermes/skills/hq" ] && [ "$(ls -A "$T/s1/.hermes/skills/hq")" = SKILL.md ] && [ "$(cat "$T/s1/.hermes/skills/hq/SKILL.md")" = mine ]'
check "a marketplace of that name that an account already has is not pointed somewhere else" '! grep -q "^$T/s1/.claude-work plugin marketplace add" "$G/claude.calls"'
check "the Claude Code plugin is installed from the clone, for each account" 'grep -q "^default plugin marketplace add $T/s1/hq$" "$G/claude.calls" && grep -q "^default plugin install hq@hq-for-agents$" "$G/claude.calls" && grep -q "^$T/s1/.claude-work plugin install hq@hq-for-agents$" "$G/claude.calls"'
n="$(wc -l < "$G/claude.calls")"; setup "$T/s1" --machine one; rc=$?
check "a second run changes nothing and says so" '[ "$rc" = 0 ] && grep -q "is already an HQ on this machine" "$T/setup.out" && grep -q "nothing needed changing" "$T/setup.out" && [ "$(wc -l < "$G/claude.calls")" = "$n" ] && [ "$(grep -c "^repo create" "$G/calls")" = 1 ] && [ "$(git -C "$T/s1/hq" log --format=%s | grep -c "^hq: init")" = 1 ]'
mkdir -p "$T/s2/.codex"; setup "$T/s2" --machine two --no-skill; rc=$?
check "another machine: the same command clones the HQ that exists and connects the machine" '[ "$rc" = 0 ] && grep -q "found your HQ: alex/hq" "$T/setup.out" && [ "$(grep -c "^repo create" "$G/calls")" = 1 ] && grep -q "^HQ_MACHINE=two$" "$T/s2/.config/hq/env" && [ "$(git -C "$T/s2/hq" log --format=%s | grep -c "^hq: init")" = 1 ]'
check "another machine: its first sync reaches the repo" 'git --git-dir="$G/alex/hq.git" cat-file -e HEAD:machines/alex-two.json'
check "--no-skill installs no skill" '[ ! -e "$T/s2/.codex/skills/hq" ] && [ ! -L "$T/s2/.codex/skills/hq" ]'
mkdir -p "$T/s8/.claude"; echo '{}' > "$T/s8/.claude/settings.json"; setup "$T/s8" --machine eight; rc=$?
check "a fresh machine set up with the one command ends with nothing to fix and nothing left by hand" '[ "$rc" = 0 ] && ! grep -q "^FIX" "$T/setup.out" && grep -q "^doctor: all good$" "$T/setup.out" && ! grep -q "^By hand" "$T/setup.out"'
mkdir -p "$T/s3/hq/companies"; setup "$T/s3" --machine three; rc=$?
check "a folder that is something else stops setup.sh, untouched" '[ "$rc" = 1 ] && grep -q "exists and is not an HQ" "$T/setup.out" && [ "$(ls -A "$T/s3/hq")" = companies ] && [ ! -e "$T/s3/.config" ]'
setup "$T/s3" --machine three --dir "$T/s3/my-hq"; rc=$?
check "--dir puts HQ in another folder" '[ "$rc" = 0 ] && [ "$T/s3/.local/bin/hq" -ef "$T/s3/my-hq/bin/hq" ] && [ "$(ls -A "$T/s3/hq")" = companies ]'
: > "$G/alex/hq.git/PUBLIC"; setup "$T/s4" --machine four; rc=$?; rm "$G/alex/hq.git/PUBLIC"
check "a public repo stops setup.sh before it clones" '[ "$rc" = 1 ] && grep -q "alex/hq is public" "$T/setup.out" && [ ! -e "$T/s4/hq" ] && [ ! -e "$T/s4/.config" ]'
git init -q --bare -b main "$G/alex/notes.git"; setup "$T/s4" --machine four --repo alex/notes; rc=$?
check "a repo that is not an HQ stops setup.sh before it clones" '[ "$rc" = 1 ] && grep -q "alex/notes exists and is not an HQ" "$T/setup.out" && [ ! -e "$T/s4/hq" ]'
( mkdir -p "$G/half/bin" && cd "$G/half" && git init -q -b main && git config user.email t@e.x && git config user.name t && echo x > bin/hq && git add -A && git commit -qm half ) && git clone -q --bare "$G/half" "$G/alex/half.git"
setup "$T/s4" --machine four --repo alex/half; rc=$?
check "a repo with bin/hq and no install.sh is not an HQ either, and is not cloned" '[ "$rc" = 1 ] && grep -q "alex/half exists and is not an HQ" "$T/setup.out" && [ ! -e "$T/s4/hq" ]'
# a clone that is already here, whose GitHub repo has since been made public
git -C "$T/s2/hq" config remote.origin.url https://github.com/alex/hq.git; : > "$G/alex/hq.git/PUBLIC"; cp "$T/s2/.config/hq/env" "$T/s2env.before"
setup "$T/s2" --machine renamed; rc=$?
git -C "$T/s2/hq" config remote.origin.url "$G/alex/hq.git"; rm "$G/alex/hq.git/PUBLIC"
check "a rerun stops when the HQ's repo has become public, before install.sh changes anything" '[ "$rc" = 1 ] && grep -q "alex/hq is public" "$T/setup.out" && cmp -s "$T/s2/.config/hq/env" "$T/s2env.before"'
cp "$T/s2/.config/hq/env" "$T/s2env.before"; setup "$T/s2" --machine renamed --no-skill --repo alex/other; rc=$?   # s2's origin is a folder
check "a rerun with --repo stops when the origin of the folder cannot be held against it" '[ "$rc" = 1 ] && grep -q "cannot tell whether $T/s2/hq is alex/other" "$T/setup.out" && cmp -s "$T/s2/.config/hq/env" "$T/s2env.before"'
# GitHub keeps the capitals of a login; someone types --repo without them
git -C "$T/s2/hq" config remote.origin.url https://github.com/Alex/HQ.git
setup "$T/s2" --machine two --no-skill --repo alex/hq; rc=$?
git -C "$T/s2/hq" config remote.origin.url "$G/alex/hq.git"
check "a rerun accepts --repo typed in another case than GitHub's" '[ "$rc" = 0 ] && grep -q "is already an HQ on this machine" "$T/setup.out" && ! grep -q "not alex/hq" "$T/setup.out"'
: > "$G/stale-account"; setup "$T/s5" --machine five --no-skill; rc=$?; rm "$G/stale-account"
check "a stale login of another gh account does not stop setup.sh" '[ "$rc" = 0 ] && grep -q "found your HQ: alex/hq" "$T/setup.out" && [ -f "$T/s5/hq/log.md" ]'
# gh is logged in and git by itself is not (a file named git-no-login): the clone works, and no later sync would
: > "$G/git-no-login"; setup "$T/s6" --machine six --no-skill; rc=$?; rm "$G/git-no-login"
check "setup.sh stops when git cannot reach the repo gh just cloned, and says how to fix it" '[ "$rc" = 1 ] && grep -q "gh auth setup-git" "$T/setup.out" && [ -d "$T/s6/hq" ] && [ ! -e "$T/s6/.config" ]'
git -C "$T/s6/hq" config remote.origin.url "$G/alex/hq.git"; setup "$T/s6" --machine six --no-skill; rc=$?
check "after that fix, the same command finishes the setup" '[ "$rc" = 0 ] && grep -q "^HQ_MACHINE=six$" "$T/s6/.config/hq/env"'
# an HQ whose engine is older than this setup.sh: its install.sh --uninstall does not know what setup.sh adds (s2 has no skill yet)
perl -pi -e 's/setup-plugins/setup-plugs/g' "$T/s2/hq/install.sh"; setup "$T/s2" --machine two; rc=$?; git -C "$T/s2/hq" checkout -q -- install.sh
check "with an older engine in the HQ, setup.sh says that --uninstall leaves the skill until hq upgrade" '[ "$rc" = 0 ] && [ -L "$T/s2/.codex/skills/hq" ] && grep -q "older than this setup.sh" "$T/setup.out"'
setup "$T/s2" --machine two; rc=$?
check "and says nothing of it when it installs nothing" '[ "$rc" = 0 ] && ! grep -q "older than this setup.sh" "$T/setup.out"'
HOME="$T/s1" HQ_CONFIG="$T/s1/.config/hq/env" FAKE_GH="$G" CLAUDE_CONFIG_DIR="$T/s1/.claude-work" PATH="$G/bin:$T/s1/.local/bin:$PATH" bash "$T/s1/hq/install.sh" --uninstall >/dev/null 2>&1
check "--uninstall removes the marketplace only where setup.sh added it" 'grep -q "^default plugin marketplace remove hq-for-agents$" "$G/claude.calls" && ! grep -q "^$T/s1/.claude-work plugin marketplace remove" "$G/claude.calls"'
check "--uninstall removes the Claude Code plugin from the accounts setup.sh installed it in" 'grep -q "^default plugin uninstall hq@hq-for-agents$" "$G/claude.calls" && grep -q "^$T/s1/.claude-work plugin uninstall hq@hq-for-agents$" "$G/claude.calls" && [ ! -e "$T/s1/.config/hq/setup-plugins" ]'
check "--uninstall removes the skill link setup.sh made, and not someone's own skill" '[ ! -e "$T/s1/.codex/skills/hq" ] && [ ! -L "$T/s1/.codex/skills/hq" ] && [ -f "$T/s1/.hermes/skills/hq/SKILL.md" ]'
else SKIP=$((SKIP+1)); echo "  skip setup.sh (template only)"; fi

echo "== hq upgrade: only engine files change, and only after the new engine's tests pass"
# a fake engine source: this engine as v9.9.9 with a protocol change and a stub test suite,
# plus a branch whose tests fail
E="$T/engine-src"; mkdir -p "$E"
( cd "$SRC" && tar --exclude=.git -cf - . ) | ( cd "$E" && tar -xf - )
( cd "$E" && perl -pi -e 's/^VERSION = ".*"$/VERSION = "9.9.9"/' bin/hq && echo "Protocol marker two." >> engine/protocol.md \
  && printf '#!/bin/bash\necho "candidate tests ran"\n' > tests/test_hq.sh \
  && git init -q -b main && git config user.email t@e.x && git config user.name t && git add -A && git commit -qm v9.9.9 && git tag v9.9.9 \
  && git checkout -qb broken && printf '#!/bin/bash\necho "candidate tests broke"; exit 1\n' > tests/test_hq.sh && git commit -qam broken \
  && git checkout -qb claims-owner main && echo "areas/" >> .hq/engine-files && git commit -qam claims-owner \
  && git checkout -qb claims-snippet main && echo "system/snippet.md" >> .hq/engine-files && git commit -qam claims-snippet \
  && git checkout -qb claims-new main && echo "system/my-new-page.md" >> .hq/engine-files && echo "The engine's page." > system/my-new-page.md && git add -A && git commit -qm claims-new \
  && git checkout -qb ships-link main && ln -s /etc/hosts engine/hosts && git add engine/hosts && git commit -qm ships-link \
  && git checkout -q main )
export GIT_ALLOW_PROTOCOL=file  # the upgrade must only ever reach the fake source, never the network
A sync >/dev/null 2>&1
( cd "$T/A" && E="$E" perl -0pi -e 's/\{\n/{\n  "engine": {"source": "$ENV{E}"},\n/' .hq/config.json )
A save "engine source for the upgrade test" .hq/config.json -s claude-code >/dev/null 2>&1
check "the engine source is set in the repo config" 'grep -q "engine-src" "$T/A/.hq/config.json"'
head0=$(git -C "$T/A" rev-parse HEAD)
echo "# a local edit" >> "$T/A/install.sh"
out=$(A upgrade -s claude-code 2>&1); check "uncommitted edits to an engine file are refused" '[[ "$out" == *"uncommitted edits: install.sh"* ]] && [ "$(git -C "$T/A" rev-parse HEAD)" = "$head0" ]'
git -C "$T/A" checkout -q -- install.sh
out=$(A upgrade --ref broken -s claude-code 2>&1); echo "$out" | tail -2 | sed 's/^/    /'
check "failing candidate tests change nothing" '[[ "$out" == *"tests failed"* ]] && [ -z "$(git -C "$T/A" status --porcelain)" ] && [ "$(git -C "$T/A" rev-parse HEAD)" = "$head0" ] && ! grep -q 9.9.9 "$T/A/bin/hq"'
cat > "$T/builtin.py" <<'PY'
import sys
from importlib.machinery import SourceFileLoader
from importlib.util import module_from_spec, spec_from_loader
spec = spec_from_loader("hq", SourceFileLoader("hq", sys.argv[1] + "/bin/hq")); hq = module_from_spec(spec); spec.loader.exec_module(hq)
listed = [l.strip() for l in open(sys.argv[1] + "/.hq/engine-files") if l.strip() and not l.startswith("#")]
sys.exit(0 if list(hq.BUILTIN_ENGINE_PATHS) == listed else 1)
PY
check "the built-in engine paths match .hq/engine-files" '"$PY" "$T/builtin.py" "$SRC"'
out=$(A upgrade --ref claims-owner -s claude-code 2>&1); check "a release claiming owner data is refused" '[[ "$out" == *"areas/, which belongs to the owner"* ]] && [ -z "$(git -C "$T/A" status --porcelain)" ]'
out=$(A upgrade --ref claims-snippet -s claude-code 2>&1); check "a release claiming an existing owner file is refused" '[[ "$out" == *"claims system/snippet.md"* ]] && [ -z "$(git -C "$T/A" status --porcelain)" ]'
# B saves its own page at a path the release claims; A has not pulled it when its upgrade starts
B sync >/dev/null 2>&1; echo "B's own page." > "$T/B/system/my-new-page.md"; B save "a page of our own" system/my-new-page.md -s codex >/dev/null 2>&1
out=$(A upgrade --ref claims-new -s claude-code 2>&1); echo "$out" | tail -1 | sed 's/^/    /'
check "an owner file that arrives with the upgrade's own pull is not overwritten" '[[ "$out" == *"claims system/my-new-page.md"*"arrived with the pull"* ]] && grep -q "B.s own page" "$T/A/system/my-new-page.md" && [ -z "$(git -C "$T/A" status --porcelain)" ] && ! grep -q my-new-page "$T/A/.hq/engine-files"'
out=$(A upgrade --ref ships-link -s claude-code 2>&1); check "a release shipping a symbolic link is refused" '[[ "$out" == *"symbolic links"* ]] && [ -z "$(git -C "$T/A" status --porcelain)" ] && [ ! -e "$T/A/engine/hosts" ]'
mkdir -p "$T/outside" && ln -s "$T/outside" "$T/A/skills" && git -C "$T/A" add skills && git -C "$T/A" commit -qm "a symlink in the HQ"
out=$(A upgrade -s claude-code 2>&1); check "an upgrade never writes through a symbolic link in the HQ" '[[ "$out" == *"symbolic links"* ]] && [ -z "$(ls -A "$T/outside")" ]'
git -C "$T/A" reset -q --hard HEAD~1
out=$(A upgrade --dry-run -s claude-code 2>&1)
check "--dry-run lists the changes and changes nothing" '[[ "$out" == *"-> 9.9.9"* && "$out" == *"bin/hq"* && "$out" == *"engine/protocol.md"* && "$out" == *"dry run"* ]] && [ -z "$(git -C "$T/A" status --porcelain)" ]'
( cd "$T/A" && perl -pi -e 's/Note one, edited on B\./Note one, edited on B, unsaved on A./' areas/work/app.md )
out=$(A upgrade -s claude-code 2>&1); echo "$out" | tail -3 | sed 's/^/    /'
check "the upgrade lands the newest release" '[ "$(A version)" = "hq 9.9.9" ] && [[ "$out" == *"tests passed"* ]]'
up=$(git -C "$T/A" log --format=%H --grep "upgrade engine to 9.9.9" -1)
check "the upgrade commit touches only engine-owned paths" '[ -n "$up" ] && ! git -C "$T/A" show --name-only --format= "$up" | grep -vqE "^(bin/hq|install.sh|setup.sh|engine/|tests/|skills/hq/|\.claude-plugin/|\.github/workflows/test.yml|\.gitattributes|system/(compile|connect|gbrain|how-hq-works|lint|mailbox|surfaces)\.md|\.hq/engine-files)"'
tcheck "owner text is untouched" 'grep -q "edited on A" "$T/A/AGENTS.md" && grep -q "Intro line." "$T/A/areas/work/README.md"'
check "unsaved edits elsewhere stay unsaved" 'grep -q "unsaved on A" "$T/A/areas/work/app.md" && git -C "$T/A" status --porcelain | grep -q "areas/work/app.md"'
check "the new engine rebuilt AGENTS.md and pushed" 'blk "$T/A/AGENTS.md" | grep -q "Protocol marker two." && [ "$(git -C "$T/A" rev-list --count origin/main..main)" = 0 ]'
B sync >/dev/null 2>&1
check "the other machine runs the new engine after a sync" '[ "$(B version)" = "hq 9.9.9" ] && blk "$T/B/AGENTS.md" | grep -q "Protocol marker two."'
out=$(A upgrade -s claude-code 2>&1); check "a second upgrade finds nothing to do" '[[ "$out" == *"already current at 9.9.9"* ]]'
git -C "$T/A" checkout -q -- areas/work/app.md
unset GIT_ALLOW_PROTOCOL

echo "== versions across machines"
export GIT_ALLOW_PROTOCOL=file
A sync >/dev/null 2>&1; B sync >/dev/null 2>&1
# B ships a newer engine with a plain git push; its now.md says which engine rendered it
( cd "$T/B" && perl -pi -e 's/^VERSION = ".*"$/VERSION = "9.9.10"/; s/The meta view across every area/The meta view (engine 9.9.10) across every area/' bin/hq \
  && git add bin/hq && git commit -qm "engine 9.9.10" && git push -q origin main )
out=$(A log done work/app "Logged while a newer engine waits" -m x -s cursor 2>&1); echo "$out" | sed 's/^/    /'
check "the old engine hands over to the newer one it pulled" '[[ "$out" == *"newer hq engine"* ]] && [ "$(A version)" = "hq 9.9.10" ]'
check "the views were rebuilt by the new engine, not the old one" 'grep -q "The meta view (engine 9.9.10)" "$T/A/now.md" && [ -z "$(git -C "$T/A" status --porcelain)" ]'
check "the update and the new views are pushed" 'git -C "$T/A" ls-tree -r --name-only origin/main updates | grep -q logged-while-a-newer-engine-waits && [ "$(git -C "$T/A" rev-list --count origin/main..main)" = 0 ] && git -C "$T/A" show origin/main:now.md | grep -q "engine 9.9.10"'
( cd "$T/A" && perl -pi -e 's/"engine": \{"source"/"engine": {"min": "99.0.0", "source"/' .hq/config.json )
out=$(A log done work/app "Too old to write" -m x -s cursor 2>&1)
check "an engine older than engine.min refuses to write" '[[ "$out" == *"needs engine >= 99.0.0; you run 9.9.10"* ]] && ! ls "$T/A/updates/"*/*/*too-old-to-write.md >/dev/null 2>&1'
out=$(A build 2>&1); check "a plain hq build is refused below engine.min too" '[[ "$out" == *"needs engine >= 99.0.0"* ]] && [ -z "$(git -C "$T/A" status --porcelain -- now.md index.md machines areas)" ]'
out=$(A context work/app --no-pull 2>&1); check "reads still work below engine.min" '[[ "$out" == *"The app"* ]]'
out=$(A doctor 2>&1); check "doctor names the engine and engine.min" '[[ "$out" == *"FIX  engine 9.9.10 (this HQ needs >= 99.0.0)"* ]]'
git -C "$T/A" checkout -q -- .hq/config.json
out=$(A doctor 2>&1); check "doctor is fine with the engine once it is new enough" '[[ "$out" == *"ok   engine 9.9.10"* ]]'
# B raises engine.min with a plain git push and no new bin/hq: A learns of it only from the pull inside its command
B sync >/dev/null 2>&1
( cd "$T/B" && perl -pi -e 's/"engine": \{"source"/"engine": {"min": "99.0.0", "source"/' .hq/config.json \
  && git add .hq/config.json && git commit -qm "engine.min 99.0.0" && git push -q origin main )
out=$(A log done work/app "Logged as the minimum rose" -m x -s cursor 2>&1)
check "a minimum raised by the pull stops the rebuild and the push" '[[ "$out" == *"committed locally, not pushed"*"engine.min to 99.0.0"* ]] && ! git -C "$T/A" ls-tree -r --name-only origin/main updates | grep -q logged-as-the-minimum-rose && [ "$(git -C "$T/A" rev-list --count origin/main..main)" -ge 1 ]'
( cd "$T/B" && git revert --no-edit HEAD >/dev/null && git push -q origin main )
git -C "$T/A" pull -q --rebase origin main  # what the refusal tells the owner to run
out=$(A sync 2>&1); check "the held-back update goes up once the minimum allows this engine" 'git -C "$T/A" ls-tree -r --name-only origin/main updates | grep -q logged-as-the-minimum-rose && [ "$(git -C "$T/A" rev-list --count origin/main..main)" = 0 ]'
# a read pulls too: when that pull brings a new engine, the same read runs again on it
B sync >/dev/null 2>&1
( cd "$T/B" && perl -pi -e 's/^VERSION = ".*"$/VERSION = "9.9.11"/; s/Recent updates \(newest first\):/Recent updates (engine 9.9.11, newest first):/' bin/hq \
  && git add bin/hq && git commit -qm "engine 9.9.11" && git push -q origin main )
out=$(A context work/app -s cursor 2>&1)
check "a read that pulls a newer engine prints with it, once" '[ "$(A version)" = "hq 9.9.11" ] && [ "$(echo "$out" | grep -c "Recent updates (engine 9.9.11, newest first):")" = 1 ] && [ "$(echo "$out" | grep -c "^HQ · ")" = 1 ]'
out=$(A context work/app -s cursor 2>&1); check "the next read is an ordinary one" '[ "$(echo "$out" | grep -c "Recent updates (engine 9.9.11, newest first):")" = 1 ]'
# B's newer engine lands between A's pull and A's push: the rejected push pulls it, and the new engine finishes the job
B sync >/dev/null 2>&1
( cd "$T/B" && perl -pi -e 's/^VERSION = ".*"$/VERSION = "9.9.12"/; s/\(engine 9\.9\.10\) across/(engine 9.9.12) across/' bin/hq \
  && git add bin/hq && git commit -qm "engine 9.9.12" )
printf '#!/bin/sh\n[ -e "%s/raced" ] && exit 0\ntouch "%s/raced"\nenv -u GIT_DIR -u GIT_WORK_TREE -u GIT_INDEX_FILE git -C "%s/B" push -q origin main\n' "$T" "$T" "$T" > "$T/A/.git/hooks/pre-push"
chmod +x "$T/A/.git/hooks/pre-push"
out=$(A log done work/app "Logged as a newer engine raced the push" -m x -s cursor 2>&1); echo "$out" | sed 's/^/    /'
rm -f "$T/A/.git/hooks/pre-push"
check "a push rejected by a newer engine hands over to it" '[ -e "$T/raced" ] && [[ "$out" == *"newer hq engine"* ]] && [ "$(A version)" = "hq 9.9.12" ]'
check "the views after the race come from the new engine and are pushed" 'grep -q "The meta view (engine 9.9.12)" "$T/A/now.md" && [ "$(git -C "$T/A" rev-list --count origin/main..main)" = 0 ] && git -C "$T/A" show origin/main:now.md | grep -q "engine 9.9.12" && git -C "$T/A" ls-tree -r --name-only origin/main updates | grep -q logged-as-a-newer-engine-raced-the-push'
unset GIT_ALLOW_PROTOCOL

echo
echo "PASS $PASS  FAIL $FAIL$([ "$SKIP" -gt 0 ] && echo "  SKIP $SKIP")   (sandbox: $T)"
[ "$FAIL" -eq 0 ]
