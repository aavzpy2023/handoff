#!/usr/bin/env bash
# Tells `open` whether anything moved since the note was saved, so unchanged
# projects are not verified again.
#
#   handoff_state.sh path  [dir]   print the note's path
#   handoff_state.sh stamp [dir]   record the project's current state in the note
#   handoff_state.sh check [dir]   print the verdict, what changed, and live tmux jobs
#   handoff_state.sh open  [dir]   check, then print the note
#
# Verdicts: same | old (unchanged, but saved over HANDOFF_MAX_HOURS ago) |
#           changed | unknown (no usable stamp) | none (no note)
set -u

cmd=${1:-}
dir=${2:-$PWD}
max_hours=${HANDOFF_MAX_HOURS:-24}

dir=$(cd "$dir" 2>/dev/null && pwd) || { echo "no such directory: ${2:-}" >&2; exit 2; }
if root=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null); then kind=git; else kind=files root=$dir; fi

# Claude Code names a project folder after its path, every other character as "-".
slug=$(printf '%s' "$root" | sed 's/[^A-Za-z0-9]/-/g')
note="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects/$slug/memory/handoff-pending.md"

git_hash() {
  {
    git -C "$root" rev-parse HEAD 2>/dev/null
    git -C "$root" status --porcelain -b   # -b: a push or fetch counts as a change
    git -C "$root" diff HEAD 2>/dev/null
    # Untracked files by size and mtime: they can be large datasets.
    (cd "$root" && git ls-files -oz --exclude-standard |
      while IFS= read -r -d '' f; do ls -ldn -- "$f"; done)
  } | git hash-object --stdin
}

# Directories are included because deleting a file only shows in its parent's mtime.
newer_files() {
  local ref
  ref=$(mktemp) || return 1
  TZ=UTC touch -t "$1" "$ref"
  find "$root" -mindepth 1 \
    \( -name '.*' -o -name node_modules -o -name venv -o -name __pycache__ \) -prune -o \
    \( -type f -o -type d \) -newer "$ref" -print 2>/dev/null | head -20
  rm -f "$ref"
}

field() { printf '%s\n' "$stamp" | sed -n "s/.* $1=\([^ ]*\).*/\1/p"; }

stamp_note() {
  [ -f "$note" ] || { echo "no note: $note" >&2; exit 1; }
  local line tmp
  line="<!-- handoff-state epoch=$(date +%s) utc=$(date -u +%Y%m%d%H%M.%S) kind=$kind"
  [ "$kind" = git ] &&
    line="$line head=$(git -C "$root" rev-parse -q --verify HEAD || echo none) hash=$(git_hash)"
  tmp=$(mktemp) || exit 1
  grep -v '^<!-- handoff-state ' "$note" > "$tmp"
  printf '%s -->\n' "$line" >> "$tmp"
  cat "$tmp" > "$note"
  rm -f "$tmp"
  echo "stamped $note"
}

check() {
  local verdict=same detail='' hours='' head
  if [ ! -f "$note" ]; then echo "verdict: none ($note)"; return; fi
  stamp=$(grep '^<!-- handoff-state ' "$note" | tail -1)

  if [ -z "$stamp" ] || [ "$(field kind)" != "$kind" ]; then
    verdict=unknown
  elif [ "$kind" = git ]; then
    if [ "$(git_hash)" != "$(field hash)" ]; then
      verdict=changed
      head=$(field head)
      detail=$(git -C "$root" log --oneline "$head..HEAD" 2>/dev/null | head -10
               git -C "$root" status --porcelain -b | head -20)
    fi
  elif [ "$root" = "$HOME" ] || [ "$root" = / ]; then
    verdict=unknown   # scanning a whole home costs more than it saves
  else
    detail=$(newer_files "$(field utc)")
    [ -n "$detail" ] && verdict=changed
  fi

  if [ -n "$stamp" ]; then
    hours=$(( ($(date +%s) - $(field epoch)) / 3600 ))
    [ "$verdict" = same ] && [ "$hours" -ge "$max_hours" ] && verdict=old
  fi
  echo "verdict: $verdict${hours:+ (saved ${hours}h ago)}"
  [ -n "$detail" ] && printf 'changed since:\n%s\n' "$detail"
  echo "tmux: $(tmux ls -F '#S' 2>/dev/null | paste -sd, - | grep . || echo none)"
}

case $cmd in
  path)  echo "$note" ;;
  stamp) stamp_note ;;
  check) check ;;
  open)  check; [ -f "$note" ] && { echo "--- $note"; cat "$note"; } ;;
  *)     sed -n '2,12s/^# \{0,1\}//p' "$0" >&2; exit 2 ;;
esac
