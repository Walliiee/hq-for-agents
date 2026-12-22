#!/bin/bash
# install.sh: connect this machine and its agents to HQ. Safe to rerun.
#
#   ~/hq/install.sh [--who <name>] [--machine <name>] [--claude-hook] [--claude-account DIR=NAME] [--sync <minutes>] [--confirm-private] [--no-tools] [--uninstall]
#
#   --who            the person this machine belongs to (default: first name of the macOS account)
#   --machine        short machine name, e.g. macbook, mac-mini (default: from the hardware model)
#   --claude-hook    add a Claude Code SessionStart hook that prints HQ status for the repo a session starts in
#                    (off by default: HQ is read on request, so a rerun without it removes the hook)
#   --claude-account which Claude account a config folder is, e.g. ~/.claude=work (default: worked out per folder)
#   --sync N         macOS: add a launchd job running `hq sync` every N minutes (off by default; every hq command syncs anyway)
#   --confirm-private  the HQ repo is private: sync even when gh cannot check (no gh, or not on GitHub)
#   --no-tools       do not touch any tool's instruction files
#   --uninstall      remove everything this script added (the clone and ~/.config/hq stay)
set -euo pipefail

HQ_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
WHO=""; MACHINE=""; CLAUDE_HOOK=0; SYNC=""; CONFIRM_PRIVATE=0; TOOLS=1; UNINSTALL=0; ACCOUNT_ARGS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --who) WHO="${2:?--who needs a name}"; shift 2 ;;
    --machine) MACHINE="${2:?--machine needs a name}"; shift 2 ;;
    --claude-hook) CLAUDE_HOOK=1; shift ;;
    --claude-account) ACCOUNT_ARGS+=("${2:?--claude-account needs DIR=NAME}"); shift 2 ;;
    --sync) SYNC="${2:?--sync needs minutes}"; shift 2 ;;
    --confirm-private) CONFIRM_PRIVATE=1; shift ;;
    --no-tools) TOOLS=0; shift ;;
    --uninstall) UNINSTALL=1; shift ;;
    -h|--help) sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "install.sh: unknown option $1 (see --help)" >&2; exit 2 ;;
  esac
done

CFG_DIR="$HOME/.config/hq"; CFG="$CFG_DIR/env"
BIN_DIR="$HOME/.local/bin"
PLIST="$HOME/Library/LaunchAgents/local.hq.sync.plist"
CHANGED=()
note() { CHANGED+=("$1"); }
slugify() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | sed -e 's/æ/ae/g; s/ø/oe/g; s/å/aa/g' | tr -c 'a-z0-9\n' '-' | sed -e 's/--*/-/g; s/^-//; s/-$//'; }

# --- edit helpers (python, so multi-line edits are exact) ---------------------------------
# block <file> <put|remove>: write or remove the managed HQ section between hq:begin/hq:end. Only a section
# marked "(managed by": one that a person or an agent wrote themselves stays theirs.
block() {
  python3 - "$1" "$2" "$HQ_DIR/system/snippet.md" <<'PY'
import os, re, shutil, sys
path, mode, snippet_file = sys.argv[1], sys.argv[2], sys.argv[3]
begin = "<!-- hq:begin (managed by HQ's install.sh; edit system/snippet.md in your HQ clone instead) -->"
end = "<!-- hq:end -->"
src = open(snippet_file, encoding="utf-8").read()
m = re.search(r"<!-- snippet:start -->\n(.*?)\n<!-- snippet:end -->", src, re.S)
snippet = m.group(1).strip() if m else ""
old = open(path, encoding="utf-8").read() if os.path.exists(path) else ""
pat = re.compile(r"\n*<!-- hq:begin \(managed by[^\n]*-->.*?<!-- hq:end -->\n?", re.S)
if mode == "remove" and not pat.search(old):
    sys.exit(3)  # nothing of ours in it: not even its blank lines change
stripped = pat.sub("\n", old).rstrip("\n")
if mode == "remove":
    new = (stripped + "\n") if stripped else ""
else:
    new = (stripped + "\n\n" if stripped else "") + f"{begin}\n{snippet}\n{end}\n"
if new == old:
    sys.exit(3)  # unchanged
if mode == "remove" and not new and not os.path.islink(path):
    os.remove(path)  # the file held nothing but the HQ section
    sys.exit(0)
if old and not os.path.exists(path + ".hq-backup"):
    shutil.copy2(path, path + ".hq-backup")
os.makedirs(os.path.dirname(path), exist_ok=True)
open(path, "w", encoding="utf-8").write(new)
sys.exit(4 if mode == "put" and pat.search(old) else 0)  # 4: an older HQ section was replaced
PY
}

# hook <settings.json> <add|remove> <command>: manage the HQ SessionStart hook
hook() {
  python3 - "$1" "$2" "$3" <<'PY'
import json, os, shutil, sys
path, mode, command = sys.argv[1], sys.argv[2], sys.argv[3]
data = {}
if os.path.exists(path):
    with open(path, encoding="utf-8") as f:
        text = f.read()
    data = json.loads(text) if text.strip() else {}
before = json.dumps(data, sort_keys=True)
hooks = data.get("hooks", {})
groups = hooks.get("SessionStart", [])
def is_hq(h):
    c = h.get("command", "")
    return h.get("type") == "command" and "context --here --brief" in c and "hq" in c
kept = []
for g in groups:
    inner = [h for h in g.get("hooks", []) if not is_hq(h)]
    if inner:
        kept.append(dict(g, hooks=inner))
if mode == "add":
    kept.append({"hooks": [{"type": "command", "command": command, "timeout": 10}]})
if kept:
    hooks["SessionStart"] = kept
else:
    hooks.pop("SessionStart", None)
if hooks:
    data["hooks"] = hooks
else:
    data.pop("hooks", None)
if json.dumps(data, sort_keys=True) == before:
    sys.exit(3)  # nothing to change: leave the file exactly as it is
new = json.dumps(data, indent=2, ensure_ascii=False) + "\n"
old = open(path, encoding="utf-8").read() if os.path.exists(path) else ""
if old and not os.path.exists(path + ".hq-backup"):
    shutil.copy2(path, path + ".hq-backup")
with open(path, "w", encoding="utf-8") as f:
    f.write(new)
PY
}

claude_dirs() {
  for d in "$HOME/.claude" "$HOME"/.claude-*; do
    [ -d "$d" ] || continue
    case "$d" in *.hq-backup|*.json|*.lock) continue ;; esac
    if [ -f "$d/settings.json" ] || [ -d "$d/projects" ] || [ -f "$d/.claude.json" ]; then echo "$d"; fi
  done
}

instruction_files() {
  for d in $(claude_dirs); do echo "$d/CLAUDE.md"; done
  [ -d "$HOME/.codex" ] && echo "$HOME/.codex/AGENTS.md"
  [ -d "$HOME/.gemini" ] && echo "$HOME/.gemini/GEMINI.md"
  [ -d "$HOME/.openclaw/workspace" ] && echo "$HOME/.openclaw/workspace/AGENTS.md"
  [ -f "$HOME/.hermes/SOUL.md" ] && echo "$HOME/.hermes/SOUL.md"  # Hermes loads SOUL.md into every session
  return 0
}

# Which Claude account each Claude Code config folder is, so HQ records claude-<account> (claude-work, claude-personal).
# Explicit --claude-account wins, then what ~/.config/hq/env already says, then ~/.claude-<name> means <name>,
# then the folder's own login (read here, never stored) matched against "claude_login_rules" in .hq/config.json:
#   [{"contains": "@yourcompany.com", "account": "work"}, {"contains": "", "account": "personal"}]
# The first rule whose text appears in the login wins ("" matches any login). Without rules the folder stays
# unmapped and writes as claude-code.
claude_accounts() {
  python3 - "$1" "$HQ_DIR/.hq/config.json" "${ACCOUNT_ARGS[@]:-}" <<'PY'
import json, os, re, sys
home = os.path.realpath(os.path.expanduser("~"))
try:
    with open(sys.argv[2], encoding="utf-8") as f:
        rules = json.load(f).get("claude_login_rules") or []
except (OSError, ValueError, AttributeError):
    rules = []
norm = lambda d: os.path.realpath(os.path.expanduser(d))
short = lambda d: "~" + d[len(home):] if d.startswith(home + os.sep) else d
m = {}
for item in re.split(r"[\s,]+", sys.argv[1] or ""):
    d, _, n = item.partition("=")
    if d and n:
        m[norm(d)] = n
for a in (x for x in sys.argv[3:] if x):
    d, _, n = a.partition("=")
    if not (d and n):
        sys.exit(f"install.sh: --claude-account wants DIR=NAME, e.g. ~/.claude=work (got {a!r})")
    m[norm(d)] = n.strip().lower()
dirs = [os.path.join(home, ".claude")] + sorted(os.path.join(home, x) for x in os.listdir(home) if x.startswith(".claude-"))
for d in dirs:
    if not os.path.isdir(d) or d.endswith((".hq-backup", ".json", ".lock")) or norm(d) in m:
        continue
    if not any(os.path.exists(os.path.join(d, x)) for x in ("settings.json", "projects", ".claude.json")):
        continue
    base = os.path.basename(d)
    if base.startswith(".claude-"):
        m[norm(d)] = base[len(".claude-"):].lower()
        continue
    cfg = os.path.join(d, ".claude.json") if os.path.exists(os.path.join(d, ".claude.json")) else os.path.join(home, ".claude.json")
    try:
        with open(cfg, encoding="utf-8") as f:
            login = json.dumps(json.load(f).get("oauthAccount") or {}).lower()
    except (OSError, ValueError):
        login = ""
    for r in rules if login else []:
        if isinstance(r, dict) and str(r.get("contains", "")).lower() in login and r.get("account"):
            m[norm(d)] = str(r["account"]).strip().lower()
            break
print(" ".join(f"{short(d)}={n}" for d, n in sorted(m.items())))
PY
}

# link_state: what sits where hq gets linked. none, this (a link to this clone), hq (a link to another HQ clone),
# old (a dangling link to the clone this machine used before) or other: another program that happens to be
# called hq, which is never touched. `hq link-state` decides, so doctor agrees; if it cannot say, nothing is touched.
link_state() { HQ_CONFIG="$CFG" HQ_DIR="$HQ_DIR" python3 "$HQ_DIR/bin/hq" link-state "$BIN_DIR/hq" 2>/dev/null || echo other; }

# --- uninstall ---------------------------------------------------------------------------
if [ "$UNINSTALL" = 1 ]; then
  for f in $(instruction_files); do
    if block "$f" remove; then note "removed the HQ section from $f"; fi
  done
  for d in $(claude_dirs); do
    if [ -f "$d/settings.json" ] && hook "$d/settings.json" remove ""; then note "removed the HQ hook from $d/settings.json"; fi
  done
  for s in "$HOME/.codex/skills/hq" "$HOME/.hermes/skills/hq" "$HOME/.openclaw/skills/hq"; do  # links setup.sh made
    if [ -L "$s" ] && [ "$s" -ef "$HQ_DIR/skills/hq" ]; then rm -f "$s"; note "removed the hq skill link $s"; fi
  done
  if [ -f "$CFG_DIR/setup-plugins" ]; then  # the Claude Code accounts setup.sh installed the plugin in: added|kept, a tab, the folder
    while IFS=$'\t' read -r market d; do
      [ -n "$d" ] || continue
      plugin() { if [ "$d" = "$HOME/.claude" ]; then ( unset CLAUDE_CONFIG_DIR; claude plugin "$@" ); else CLAUDE_CONFIG_DIR="$d" claude plugin "$@"; fi; }
      if command -v claude >/dev/null && plugin uninstall hq@hq-for-agents >/dev/null 2>&1; then
        [ "$market" != added ] || plugin marketplace remove hq-for-agents >/dev/null 2>&1 || true   # only the one setup.sh added
        note "removed the hq plugin from Claude Code ($d)"
      else
        note "could not remove the hq plugin from Claude Code ($d). By hand: claude plugin uninstall hq@hq-for-agents"
      fi
    done < "$CFG_DIR/setup-plugins"
    rm -f "$CFG_DIR/setup-plugins"
  fi
  if [ -f "$PLIST" ]; then
    launchctl bootout "gui/$(id -u)" "$PLIST" 2>/dev/null || true
    rm -f "$PLIST"; note "removed the launchd sync job"
  fi
  case "$(link_state)" in this|old) rm -f "$BIN_DIR/hq"; note "removed $BIN_DIR/hq" ;; esac
  printf '%s\n' "${CHANGED[@]:-nothing to remove}"
  echo "Kept: $HQ_DIR and $CFG_DIR (delete them by hand if you want them gone). Backups of edited files end in .hq-backup."
  exit 0
fi

# --- checks ------------------------------------------------------------------------------
command -v git >/dev/null || { echo "install.sh: git is missing (xcode-select --install)" >&2; exit 1; }
command -v python3 >/dev/null || { echo "install.sh: python3 is missing (xcode-select --install)" >&2; exit 1; }
[ -d "$HQ_DIR/.git" ] || { echo "install.sh: $HQ_DIR is not a git clone of HQ" >&2; exit 1; }

# --- identity ----------------------------------------------------------------------------
# What the machine file says for one key, read the way bin/hq reads it (env_file_read): "..." may escape a
# double quote or a backslash, '...' is taken as it stands.
existing() {
  local v
  [ -f "$CFG" ] || return 0
  v="$(sed -n "s/^$1=//p" "$CFG" | tail -1)"
  case "$v" in
    \"*\") v="${v#\"}"; v="${v%\"}"; printf '%s\n' "$v" | sed 's/\\\(["\\]\)/\1/g' ;;
    \'*\') v="${v#\'}"; printf '%s\n' "${v%\'}" ;;
    *) printf '%s\n' "$v" ;;
  esac
}
[ -n "$WHO" ] || WHO="$(existing HQ_WHO)"
if [ -z "$WHO" ]; then
  full="$(id -F 2>/dev/null || true)"; WHO="${full%% *}"; [ -n "$WHO" ] || WHO="$USER"
fi
WHO="$(slugify "$WHO")"
[ -n "$MACHINE" ] || MACHINE="$(existing HQ_MACHINE)"
if [ -z "$MACHINE" ]; then
  model="$( (system_profiler SPHardwareDataType 2>/dev/null || true) | sed -n 's/.*Model Name: //p')"
  case "$model" in
    *MacBook*) MACHINE=macbook ;; *"Mac mini"*) MACHINE=mac-mini ;; *"Mac Studio"*) MACHINE=mac-studio ;;
    *iMac*) MACHINE=imac ;; *) MACHINE="$(hostname -s)" ;;
  esac
fi
MACHINE="$(slugify "$MACHINE")"
GIT_NAME="$(existing HQ_GIT_NAME)"; GIT_EMAIL="$(existing HQ_GIT_EMAIL)"
if [ -z "$GIT_EMAIL" ] && command -v gh >/dev/null && gh auth status >/dev/null 2>&1; then
  ghline="$(gh api user --jq '"\(.id) \(.login) \(.name // .login)"' 2>/dev/null || true)"
  if [ -n "$ghline" ]; then
    id="${ghline%% *}"; rest="${ghline#* }"; login="${rest%% *}"; name="${rest#* }"
    GIT_EMAIL="${id}+${login}@users.noreply.github.com"; GIT_NAME="${name%% *}"
  fi
fi
if [ -z "$GIT_EMAIL" ]; then
  GIT_EMAIL="$(git config --global user.email || true)"; GIT_NAME="$(git config --global user.name || true)"
fi
[ -n "$GIT_NAME" ] || GIT_NAME="$WHO"
ACCOUNTS="$(claude_accounts "$(existing HQ_CLAUDE_ACCOUNTS)")"

# The keys this script manages go through `hq config set`, which changes only those lines: anything else
# in the file (HQ_SNAPSHOT_SKIP, HQ_REPOS_FILE, comments) stays exactly as it was.
mkdir -p "$CFG_DIR"
before="$(cat "$CFG" 2>/dev/null || true)"
cfg() { HQ_CONFIG="$CFG" HQ_DIR="$HQ_DIR" python3 "$HQ_DIR/bin/hq" config "$@" >/dev/null; }
LINK_STATE="$(link_state)"  # asked before HQ_DIR changes: it tells a link to this machine's earlier clone from a stranger's
cfg set HQ_DIR "$HQ_DIR"; cfg set HQ_WHO "$WHO"; cfg set HQ_MACHINE "$MACHINE"
cfg set HQ_GIT_NAME "$GIT_NAME"; cfg set HQ_GIT_EMAIL "$GIT_EMAIL"
if [ -n "$ACCOUNTS" ]; then cfg set HQ_CLAUDE_ACCOUNTS "$ACCOUNTS"; else cfg unset HQ_CLAUDE_ACCOUNTS; fi
if [ "$(cat "$CFG" 2>/dev/null || true)" != "$before" ]; then
  note "wrote $CFG ($WHO on $MACHINE, commits as $GIT_NAME <${GIT_EMAIL:-unset}>)"
  [ -z "$ACCOUNTS" ] || note "Claude Code accounts: $ACCOUNTS"
fi
git -C "$HQ_DIR" config pull.rebase true
if [ -n "$GIT_EMAIL" ]; then
  git -C "$HQ_DIR" config user.name "$GIT_NAME"; git -C "$HQ_DIR" config user.email "$GIT_EMAIL"
fi

# --- the command ---------------------------------------------------------------------------
# Another tool can ship a command that is also called hq. It is never replaced, and the rest of this script
# then runs this HQ's engine by its full path.
mkdir -p "$BIN_DIR"
HQ_CMD="$BIN_DIR/hq"
case "$LINK_STATE" in
  this) ;;
  none|hq|old) ln -sf "$HQ_DIR/bin/hq" "$BIN_DIR/hq"; note "linked $BIN_DIR/hq" ;;
  *) HQ_CMD="$HQ_DIR/bin/hq"
     note "NOT LINKED: $BIN_DIR/hq is another program, left as it is. Move it away and rerun install.sh, or call this HQ as $HQ_DIR/bin/hq." ;;
esac
chmod +x "$HQ_DIR/bin/hq" "$HQ_DIR/install.sh"
case ":$PATH:" in *":$BIN_DIR:"*) ;; *) note "NOTE: $BIN_DIR is not on PATH; add it to your shell profile" ;; esac
first="$(command -v hq 2>/dev/null || true)"
HQ_SAY="$HQ_DIR/bin/hq"  # how the messages below name the command: plain hq only when that reaches this HQ
if [ -n "$first" ] && [ "$first" -ef "$HQ_DIR/bin/hq" ]; then HQ_SAY="hq"; fi
if [ -n "$first" ] && ! [ "$first" -ef "$HQ_DIR/bin/hq" ]; then
  fix=""; [ "$HQ_CMD" != "$BIN_DIR/hq" ] || fix=" Put $BIN_DIR ahead of $(dirname "$first") on PATH, or remove $first if you do not use it."
  note "NOTE: on PATH, hq is $first and not this HQ. Agents that run hq reach that program.$fix"
fi

# --- tools ---------------------------------------------------------------------------------
if [ "$TOOLS" = 1 ]; then
  for f in $(instruction_files); do
    case "$(HQ_CONFIG="$CFG" HQ_DIR="$HQ_DIR" python3 "$HQ_DIR/bin/hq" section "$f" || true)" in
      managed|none) ;;
      own) note "left $f alone: it has an HQ section of its own"; continue ;;
      import) note "left $f alone: it imports a file with the HQ section"; continue ;;
      link) note "left $f alone: it is a link to another file. To add the HQ section there, paste it from system/snippet.md"; continue ;;
      *) note "WARNING: could not check $f, so left it alone"; continue ;;
    esac
    rc=0; block "$f" put || rc=$?
    case "$rc" in
      0) note "added the HQ section to $f" ;;
      4) note "updated the HQ section in $f" ;;
      3) ;;
      *) note "WARNING: could not edit $f" ;;
    esac
  done
fi
# HQ is read on request, not at every session start, so the hook is off unless asked for (and a rerun removes it).
cmd="\"$HQ_CMD\" context --here --brief --no-pull 2>/dev/null || true"
for d in $(claude_dirs); do
  if [ "$CLAUDE_HOOK" = 1 ]; then
    if hook "$d/settings.json" add "$cmd"; then note "added the HQ SessionStart hook to $d/settings.json"; fi
  elif [ "$TOOLS" = 1 ] && [ -f "$d/settings.json" ]; then
    if hook "$d/settings.json" remove ""; then note "removed the HQ SessionStart hook from $d/settings.json (HQ is read on request)"; fi
  fi
done

# --- is the HQ repo private? ---------------------------------------------------------------
# Machine snapshots list your local repos, branches and latest commits, so nothing syncs (and no
# sync job starts) until the remote is known to be private: a folder on this machine, a private
# GitHub repo by gh, or the user's own yes (--confirm-private, or an answer at the prompt).
remote="$(git -C "$HQ_DIR" remote get-url origin 2>/dev/null || true)"
privacy="unknown"
case "$remote" in
  "") privacy="private" ;;                      # no remote: nothing leaves this machine
  /*|./*|../*|file://*) privacy="private" ;;    # a folder on this machine
esac
if [ "$privacy" = unknown ] && command -v gh >/dev/null; then
  repo="$(printf '%s' "$remote" | sed -n -E 's#.*github\.com[:/]([^/]+/[^/]+)$#\1#p' | sed -e 's/\.git$//')"
  vis=""; [ -z "$repo" ] || vis="$(gh repo view "$repo" --json visibility -q .visibility 2>/dev/null || true)"
  case "$vis" in PRIVATE|INTERNAL) privacy="private" ;; PUBLIC) privacy="public" ;; esac
fi
if [ "$privacy" = unknown ]; then
  if [ "$CONFIRM_PRIVATE" = 1 ]; then
    privacy="private"
  elif [ -t 0 ]; then
    read -r -p "Could not check that $remote is private (needs gh). Is it private? [y/N] " answer || answer=""
    case "$answer" in [yY]*) privacy="private" ;; esac
  fi
fi

# --- optional sync job ---------------------------------------------------------------------
if [ -n "$SYNC" ] && [ "$privacy" != private ]; then
  [ "$privacy" = public ] && [ -f "$PLIST" ] && { launchctl bootout "gui/$(id -u)" "$PLIST" 2>/dev/null || true; rm -f "$PLIST"; note "removed the launchd sync job: $remote is public"; }
  note "NO SYNC JOB: $remote is not confirmed private. Make it private, then rerun with --sync $SYNC (add --confirm-private if gh cannot check)."
  SYNC=""
fi
if [ -n "$SYNC" ] && [ "$(uname)" != Darwin ]; then
  note "--sync uses launchd (macOS). Elsewhere add a cron line: */$SYNC * * * * $HQ_DIR/bin/hq sync --quiet -s hq-sync"
  SYNC=""
fi
if [ -n "$SYNC" ]; then
  case "$SYNC" in ''|*[!0-9]*) echo "install.sh: --sync takes minutes, e.g. --sync 15" >&2; exit 2 ;; esac
  mkdir -p "$(dirname "$PLIST")"
  cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>local.hq.sync</string>
  <key>ProgramArguments</key>
  <array><string>$HQ_DIR/bin/hq</string><string>sync</string><string>--quiet</string><string>-s</string><string>hq-sync</string></array>
  <key>StartInterval</key><integer>$((SYNC * 60))</integer>
  <key>RunAtLoad</key><true/>
  <key>EnvironmentVariables</key><dict><key>PATH</key><string>$PATH</string></dict>
  <key>StandardOutPath</key><string>$CFG_DIR/sync.log</string>
  <key>StandardErrorPath</key><string>$CFG_DIR/sync.log</string>
</dict>
</plist>
EOF
  launchctl bootout "gui/$(id -u)" "$PLIST" 2>/dev/null || true
  launchctl bootstrap "gui/$(id -u)" "$PLIST"
  note "launchd job local.hq.sync runs hq sync every $SYNC minutes (log: $CFG_DIR/sync.log)"
fi

# --- the first sync (only to a private remote; see above), then the check --------------------
# The sync comes first: it sets up what a new machine lacks (the merge driver, the repo list), so the
# check shows the machine as it now is.
case "$privacy" in
  private) "$HQ_CMD" sync -s human || true ;;
  public)  note "NOT SYNCED: $remote is a public repo. Make it private (gh repo edit --visibility private), then run $HQ_SAY sync." ;;
  *)       note "NOT SYNCED: could not check that $remote is private. Rerun with --confirm-private once it is, or run $HQ_SAY sync yourself." ;;
esac
echo
doctor="$("$HQ_CMD" doctor 2>&1)" || true
printf '%s\n' "$doctor"
echo
echo "HQ is connected on $MACHINE for $WHO."
printf '  %s\n' "${CHANGED[@]:-nothing needed changing}"
# Left to the person: only what this machine still needs. The check above names the tools without the skill.
# Whether the Cursor and Codex steps were done cannot be seen from here, so those two lines say when they apply.
by_hand=()
noskill="$(printf '%s\n' "$doctor" | sed -n -E 's/^-- +hq skill for (.*): not installed.*$/\1/p' | paste -sd, - | sed 's/,/, /g')"
[ -z "$noskill" ] || by_hand+=("Skills: install the hq skill for $noskill (README.md, 'Set it up', step 3).")
[ ! -d "$HOME/.cursor" ] || by_hand+=("Cursor, if you have not yet: paste the section from system/snippet.md into Settings > Rules > User Rules.")
[ ! -d "$HOME/.codex" ] || by_hand+=("Codex, the first time it runs hq: approve running it outside the sandbox, and choose always.")
if [ "${#by_hand[@]}" -gt 0 ]; then
  echo
  echo "By hand (each step is in $HQ_DIR/system/connect.md):"
  printf '  %s\n' "${by_hand[@]}"
fi
