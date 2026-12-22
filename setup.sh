#!/bin/bash
# setup.sh: from nothing to a working HQ on this machine, in one command. Safe to rerun.
#
#   bash <(curl -fsSL https://raw.githubusercontent.com/Walliiee/hq-for-agents/main/setup.sh) --machine laptop
#
# The first machine gets your own private copy of the template (<your GitHub login>/hq), cloned to ~/hq and
# prepared with `hq init`. Every other machine clones that copy. Both then run install.sh and get the hq skill.
# It stops before changing anything when the folder is already something else, when the repo is public or is
# not an HQ, or when gh is not logged in; and right after cloning when git by itself cannot reach the repo.
set -euo pipefail

usage() {
  cat <<'EOF'
setup.sh: from nothing to a working HQ on this machine, in one command. Safe to rerun.

  --dir <folder>       where HQ lives on this machine (default: ~/hq)
  --repo <owner/name>  your private HQ repo (default: <your GitHub login>/hq)
  --no-skill           do not install the hq skill for any tool
  Passed on to install.sh: --who <name>, --machine <name>, --claude-account DIR=NAME, --sync <minutes>,
                       --claude-hook, --confirm-private, --no-tools

To take HQ off a machine again: <folder>/install.sh --uninstall
EOF
}

TEMPLATE="${HQ_TEMPLATE:-Walliiee/hq-for-agents}"
DIR="$HOME/hq"; REPO=""; SKILL=1; WHO=""; MACHINE=""; PASS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --dir) DIR="${2:?--dir needs a folder}"; shift 2 ;;
    --repo) REPO="${2:?--repo needs owner/name}"; shift 2 ;;
    --no-skill) SKILL=0; shift ;;
    --who) WHO="${2:?--who needs a name}"; PASS+=("$1" "$2"); shift 2 ;;
    --machine) MACHINE="${2:?--machine needs a name}"; PASS+=("$1" "$2"); shift 2 ;;
    --claude-account|--sync) PASS+=("$1" "${2:?$1 needs a value}"); shift 2 ;;
    --claude-hook|--confirm-private|--no-tools) PASS+=("$1"); shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "setup.sh: unknown option $1 (see --help)" >&2; exit 2 ;;
  esac
done
case "$DIR" in /*) ;; *) DIR="$PWD/$DIR" ;; esac

say()  { echo "setup: $*"; }
stop() { echo "setup.sh: $1" >&2; [ -z "${2:-}" ] || echo "  -> $2" >&2; exit 1; }
is_hq() { [ -d "$1/.git" ] && [ -f "$1/bin/hq" ] && [ -f "$1/install.sh" ]; }
has_file() { gh api "repos/$1/contents/$2" >/dev/null 2>&1; }   # has_file <owner/name> <path>
repo_is_hq() { has_file "$1" bin/hq && has_file "$1" install.sh; }
public_stop() { stop "$1 is public, and machine snapshots list your local repos and their state" "gh repo edit $1 --visibility private, or choose another repo: --repo <owner>/<name>"; }
lc() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]'; }
# slug <git url>: owner/name of a GitHub remote, empty for anything else
slug() { printf '%s' "$1" | sed -n -E 's#.*github\.com[:/]([^/]+/[^/]+)$#\1#p' | sed -e 's/\.git$//'; }

# --- checks: nothing has changed yet when one of these stops the script ----------------------
command -v git >/dev/null || stop "git is not installed" "macOS: xcode-select --install; Linux: your package manager"
command -v python3 >/dev/null && python3 -c 'import sys; sys.exit(sys.version_info < (3, 9))' \
  || stop "HQ needs Python 3.9 or newer as python3" "install it, then run this again"
[ -z "$REPO" ] || case "$REPO" in */*/*|/*|*/) stop "--repo takes owner/name, for example alex/hq" ;; */*) ;; *) stop "--repo takes owner/name, for example alex/hq" ;; esac

CREATED=0
if [ -e "$DIR" ] || [ -L "$DIR" ]; then
  is_hq "$DIR" || stop "$DIR exists and is not an HQ (another tool may use that folder)" "choose another folder: --dir ~/my-hq"
  origin="$(git -C "$DIR" config --get remote.origin.url 2>/dev/null || true)"; have="$(slug "$origin")"
  # an origin that is no plain GitHub address (a folder, another host, an ssh alias) cannot be held against --repo
  [ -z "$REPO" ] || [ -n "$have" ] || stop "cannot tell whether $DIR is $REPO: its origin is ${origin:-not set}" "leave --repo out to use the HQ in $DIR, or choose another folder for $REPO: --dir ~/my-hq"
  # GitHub keeps the capitals of a name and takes it in any case, so alex/hq and Alex/HQ are one repo
  [ -z "$REPO" ] || [ -z "$have" ] || [ "$(lc "$have")" = "$(lc "$REPO")" ] || stop "$DIR is the HQ $have, not $REPO" "choose another folder for $REPO: --dir ~/my-hq"
  [ -n "$REPO" ] || REPO="$have"
  # a clone made earlier, or by hand, needs no gh; where gh can tell that its repo is public, stop as for a new one
  if [ -n "$have" ] && command -v gh >/dev/null; then
    [ "$(gh repo view "$have" --json visibility -q .visibility 2>/dev/null || true)" != PUBLIC ] || public_stop "$have"
  fi
  say "$DIR is already an HQ on this machine"
else
  command -v gh >/dev/null || stop "gh (the GitHub CLI) is not installed" "install it from https://cli.github.com and run gh auth login, or follow 'By hand' in the README"
  # asked of GitHub as the account gh uses: `gh auth status` also fails when some other account's login is stale
  login="$(gh api user -q .login 2>/dev/null || true)"
  [ -n "$login" ] || stop "gh is not logged in to github.com, or cannot reach it" "gh auth status says which; to log in: gh auth login"
  [ -n "$REPO" ] || REPO="$login/hq"
  vis="$(gh repo view "$REPO" --json visibility -q .visibility 2>/dev/null || true)"
  if [ -z "$vis" ]; then
    say "creating $REPO as a private repo from $TEMPLATE"
    gh repo create "$REPO" --private --template "$TEMPLATE" >/dev/null || stop "could not create $REPO" "check gh auth status, or choose another name: --repo <owner>/<name>"
    CREATED=1
    # GitHub fills a new copy of a template a moment after it creates the repo
    n=0; until repo_is_hq "$REPO"; do
      n=$((n + 1)); [ "$n" -lt 30 ] || stop "$REPO was created, but its files have not arrived yet" "run this again in a minute"
      sleep 2
    done
  else
    [ "$vis" != PUBLIC ] || public_stop "$REPO"
    repo_is_hq "$REPO" || stop "$REPO exists and is not an HQ" "choose another name: --repo <owner>/<name>"
    say "found your HQ: $REPO"
  fi
  mkdir -p "$(dirname "$DIR")"
  gh repo clone "$REPO" "$DIR" -- -q || stop "could not clone $REPO to $DIR" "check gh auth status and that $DIR can be written"
  is_hq "$DIR" || stop "$REPO was cloned to $DIR, but it is not an HQ" "remove $DIR and choose another repo: --repo <owner>/<name>"
  # gh cloned it with its own login; from here on hq syncs with plain git, which needs a login of its own
  GIT_TERMINAL_PROMPT=0 git -C "$DIR" ls-remote origin HEAD >/dev/null 2>&1 \
    || stop "gh cloned $REPO to $DIR, but git by itself cannot reach it, and hq syncs with git" "let git use your gh login: gh auth setup-git (or log git in your own way), then run this again"
fi

# --- a fresh copy of the template is prepared once ------------------------------------------
if [ ! -f "$DIR/log.md" ]; then
  say "preparing the new HQ (hq init)"
  ( [ -z "$WHO" ] || export HQ_WHO="$WHO"; [ -z "$MACHINE" ] || export HQ_MACHINE="$MACHINE"
    HQ_DIR="$DIR" python3 "$DIR/bin/hq" init ) \
    || stop "hq init did not finish" "fix what it names above and run this again; if it could not tell which tool you are, set HQ_SURFACE=human"
elif [ "$CREATED" = 0 ]; then
  say "this HQ is already prepared: skipping hq init"
fi

# --- the hq skill ----------------------------------------------------------------------------
# Before install.sh, so the check it ends with sees them. A skill someone already has, ours or their own, is never replaced.
ADDED=0
if [ "$SKILL" = 1 ]; then
  link_skill() {  # link_skill <tool folder> <label> <skills folder> [another skills folder the tool reads]
    [ -d "$1" ] || return 0
    local s; for s in "$3" "${4:-}"; do
      [ -z "$s" ] || { [ ! -e "$s/hq" ] && [ ! -L "$s/hq" ]; } || return 0
    done
    if mkdir -p "$3" && ln -s "$DIR/skills/hq" "$3/hq"; then ADDED=1; say "linked the hq skill for $2 ($3/hq)"
    else say "could not link the hq skill for $2. By hand: ln -s $DIR/skills/hq $3/hq"; fi
  }
  link_skill "$HOME/.codex" Codex "$HOME/.codex/skills" "$HOME/.agents/skills"
  link_skill "$HOME/.hermes" Hermes "$HOME/.hermes/skills"
  link_skill "$HOME/.openclaw" OpenClaw "$HOME/.openclaw/skills"

  if command -v claude >/dev/null; then
    for d in "$HOME/.claude" "$HOME"/.claude-*; do
      [ -d "$d" ] || continue
      case "$d" in *.hq-backup|*.json|*.lock) continue ;; esac
      [ -f "$d/settings.json" ] || [ -d "$d/projects" ] || [ -f "$d/.claude.json" ] || continue
      [ ! -f "$d/skills/hq/SKILL.md" ] || continue
      [ -z "$(find "$d/plugins/cache" -path '*/skills/hq/SKILL.md' 2>/dev/null | head -1)" ] || continue
      byhand="claude plugin marketplace add $DIR && claude plugin install hq@hq-for-agents"
      [ "$d" = "$HOME/.claude" ] || byhand="CLAUDE_CONFIG_DIR=$d on both: $byhand"
      # each call names its account: the shell this runs in may be set to another one
      plugin() { if [ "$d" = "$HOME/.claude" ]; then ( unset CLAUDE_CONFIG_DIR; claude plugin "$@" ); else CLAUDE_CONFIG_DIR="$d" claude plugin "$@"; fi; }
      # The marketplace is this clone, not the repo on GitHub: no second clone, and no git credentials of its own.
      # Adding one whose name is taken would point theirs at this clone, so one that is there stays as it is.
      if plugin marketplace list --json 2>/dev/null | grep -q '"name": *"hq-for-agents"'; then market=kept
      elif plugin marketplace add "$DIR" >/dev/null 2>&1; then market=added; else market=kept; fi
      if plugin install hq@hq-for-agents >/dev/null 2>&1; then
        ADDED=1; say "installed the hq plugin for Claude Code ($d)"
        mkdir -p "$HOME/.config/hq" && printf '%s\t%s\n' "$market" "$d" >> "$HOME/.config/hq/setup-plugins"   # for install.sh --uninstall
      else
        say "could not install the hq plugin for Claude Code ($d). By hand: $byhand"
      fi
    done
  fi
  # an HQ made before setup.sh existed: its install.sh --uninstall does not know what was added here
  [ "$ADDED" = 0 ] || grep -q setup-plugins "$DIR/install.sh" \
    || say "NOTE: this HQ's engine is older than this setup.sh, so its install.sh --uninstall leaves the hq skill installed here. After hq upgrade it removes it."
fi

# --- connect this machine --------------------------------------------------------------------
bash "$DIR/install.sh" ${PASS[@]+"${PASS[@]}"}

echo
echo "HQ is set up in $DIR."
echo "  Next: after the next thing an agent finishes, tell it \"log this to HQ\"."
echo "  Make it yours: the Areas table in $DIR/AGENTS.md and $DIR/.hq/config.json (README, 'Make it yours')."
echo "  Another machine: run the same command there."
