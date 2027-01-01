#!/usr/bin/env bash
# Tells `open` whether anything moved since the note was saved, so unchanged
# projects are not verified again.
#
#   handoff_state.sh path  [dir]   print the note's path
#   handoff_state.sh stamp [--hook TEXT] [dir]
#                                  record the project's current state in the note and
#                                  date its MEMORY.md line; TEXT replaces the line's
#                                  hook (adding the line if missing), "" removes it
#   handoff_state.sh check [dir]   print the verdict, what changed, and live tmux jobs
#   handoff_state.sh open  [dir]   check, then print the finished items, an index of the note and the note
#   handoff_state.sh done TAG TEXT [dir]
#                                  add a dated line to handoff-done.md, and warn if the
#                                  note still carries [TAG]
#   handoff_state.sh find WORDS [dir]
#                                  look for WORDS in the finished items and in the note
#   handoff_state.sh limit [100k | off | default]
#                                  context size at which autosave_hook.py asks for a save, in
#                                  every project of this machine; with no value, print it
#
# Verdicts: same | old (unchanged, but saved over HANDOFF_MAX_HOURS ago) |
#           changed | unknown (no usable stamp) | none (no note)
set -u

cmd=${1:-}
[ $# -gt 0 ] && shift

if [ "$cmd" = limit ]; then
  file="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/handoff-autosave-tokens"
  value=$(printf '%s' "${1:-}" | tr '[:upper:]' '[:lower:]')
  case $value in
    '') ;;
    off) echo 0 > "$file" || exit 1 ;;
    default) rm -f "$file" ;;
    *)
      number=${value%k}
      case $number in ''|0*|*[!0-9]*|????????*) number=0 ;; esac
      [ "$value" = "${value%k}" ] || number=$((number * 1000))
      # A bare 100 is a forgotten "k", and would ask for a save in every turn.
      [ "$number" -ge 10000 ] || { echo "usage: limit [100k | 100000 | off | default], from 10k up" >&2; exit 2; }
      echo "$number" > "$file" || exit 1 ;;
  esac
  if [ -s "$file" ]; then now=$(cat "$file") from="set with limit"
  elif [ -n "${HANDOFF_AUTOSAVE_TOKENS:-}" ]; then now=$HANDOFF_AUTOSAVE_TOKENS from="from HANDOFF_AUTOSAVE_TOKENS"
  else now=175000 from=default; fi
  [ "$now" = 0 ] && echo "autosave limit: off ($from)" || echo "autosave limit: $now tokens ($from)"
  exit 0
fi

hook='' hook_given=0
if [ "$cmd" = stamp ] && [ "${1:-}" = --hook ]; then
  [ $# -ge 2 ] || { echo "--hook needs a value (\"\" removes the line)" >&2; exit 2; }
  hook=$2 hook_given=1
  shift 2
fi
tag='' text='' words=''
if [ "$cmd" = done ]; then
  [ $# -ge 2 ] || { echo "usage: done TAG TEXT [dir]" >&2; exit 2; }
  tag=$(printf '%s' "$1" | tr -d '[]' | tr '[:upper:]' '[:lower:]')
  text=$(printf '%s' "$2" | tr '\n' ' ')
  case $tag in ''|*[!a-z0-9._-]*) echo "bad tag: use letters, digits, '.', '_' and '-'" >&2; exit 2 ;; esac
  [ -n "$text" ] || { echo "the text is empty" >&2; exit 2; }
  shift 2
elif [ "$cmd" = find ]; then
  case ${1:-} in *[![:space:]]*) words=$1 ;; *) echo "usage: find WORDS [dir]" >&2; exit 2 ;; esac
  shift
fi
dir=${1:-$PWD}
max_hours=${HANDOFF_MAX_HOURS:-24}
max_kb=${HANDOFF_MAX_KB:-12}

[ -d "$dir" ] || { echo "no such directory: $dir" >&2; exit 2; }
dir=$(cd "$dir" && pwd) || exit 2
if root=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null); then kind=git; else kind=files root=$dir; fi

# Claude Code names a project folder after its path, every other character as "-".
slug=$(printf '%s' "$root" | sed 's/[^A-Za-z0-9]/-/g')
note="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects/$slug/memory/handoff-pending.md"
done_log="$(dirname "$note")/handoff-done.md"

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

index_note() {
  local index tmp
  index="$(dirname "$note")/MEMORY.md"
  if [ ! -f "$index" ]; then
    [ -n "$hook" ] || return 0
    : > "$index"
  fi
  tmp=$(mktemp) || exit 1
  # The hook goes through the environment: awk -v would interpret its backslashes.
  HOOK=$(printf '%s' "$hook" | tr '\n' ' ') GIVEN=$hook_given TODAY=$(date +%F) awk '
    function entry(text) { return "- [Pending (handoff " ENVIRON["TODAY"] ")](handoff-pending.md) — " text }
    index($0, "](handoff-pending.md)") {
      if (seen++) next
      if (ENVIRON["GIVEN"] == 0) { sub(/\(handoff [0-9][^)]*\)/, "(handoff " ENVIRON["TODAY"] ")"); print }
      else if (ENVIRON["HOOK"] != "") print entry(ENVIRON["HOOK"])
      next
    }
    { print }
    END { if (!seen && ENVIRON["HOOK"] != "") print entry(ENVIRON["HOOK"]) }
  ' "$index" > "$tmp" && cat "$tmp" > "$index"
  rm -f "$tmp"
  echo "index: $(grep -F '](handoff-pending.md)' "$index" || echo 'no pending line')"
}

# Past the limit `open` gets cut by the tool that prints it, and the reader misses the end.
size_warning() {
  local bytes advice=''
  bytes=$(wc -c < "$note")
  [ "$bytes" -le $((max_kb * 1024)) ] && return 0
  [ "$cmd" = open ] && advice="the note printed below may be cut, so read it to the end and check every item of the index against it; "
  echo "size: $((bytes / 1024)) KB, over the $max_kb KB limit: ${advice}move finished items out with \`done\`, and long detail to its own file"
}

# The note is printed whole, and a long one is cut by the tool that prints it or skimmed
# by its reader. This index goes first, so it survives the cut and a missing item shows up.
note_index() {
  [ -f "$note" ] || return 0
  awk '
    NR == 1 && $0 == "---" { front = 1; next }
    front { if ($0 == "---") front = 0; next }
    /^<!-- handoff-state / { next }
    /^#+[[:space:]]/ || /^[-*][[:space:]]+\*{0,2}\[[A-Za-z0-9][A-Za-z0-9._-]*\]/ {
      if ($0 ~ /^([-*]|#+)[[:space:]]+\*{0,2}\[[A-Za-z0-9][A-Za-z0-9._-]*\]/) items++
      out = out substr($0, 1, 160) "\n"
    }
    END {
      if (items) printf "--- %d items in the note; each one reaches the agenda or is dropped out loud\n%s", items, out
    }
  ' "$note"
}

append_line() { # file, line
  if [ -s "$1" ] && [ -n "$(tail -c 1 "$1")" ]; then echo >> "$1"; fi
  printf '%s\n' "$2" >> "$1"
}

log_done() {
  local index line left
  index="$(dirname "$note")/MEMORY.md"
  mkdir -p "$(dirname "$note")" || exit 1
  [ -f "$done_log" ] || cat > "$done_log" <<'HEAD'
---
name: handoff-done
description: Finished and rejected items of this project, one dated line each. Search it by [tag] or word, do not read it whole.
metadata:
  type: project
---

HEAD
  line="- $(date +%F) [$tag] $text"
  append_line "$done_log" "$line"
  echo "logged: $line"
  grep -qF '](handoff-done.md)' "$index" 2>/dev/null ||
    append_line "$index" '- [Done log](handoff-done.md) — finished items, one line each; to know whether something was already done, search here first'
  [ -f "$note" ] || return 0
  left=$(grep -nF "[$tag]" "$note" | cut -c1-160)
  [ -z "$left" ] || printf 'still in the note, remove what is finished:\n%s\n' "$left"
  return 0
}

recent_done() {
  local total
  [ -f "$done_log" ] || return 0
  total=$(grep -c '^- ' "$done_log")
  [ "$total" -gt 0 ] || return 0
  echo "--- finished, latest $((total < 10 ? total : 10)) of $total (search the rest with \`find\`)"
  grep '^- ' "$done_log" | tail -10 | cut -c1-300
}

# An item spans several lines, so words are matched against the whole item and its
# first line is printed. mode `all` wants every word; `some`, at least half of them.
search() { # file, mode
  [ -f "$1" ] || return 0
  WORDS=$words MODE=$2 awk '
    function flush(   i, low, hits) {
      low = tolower(item)
      for (i in want) if (index(low, want[i])) hits++
      if (hits && (ENVIRON["MODE"] == "all" ? hits == total : hits * 2 >= total))
        print start ": " substr(first, 1, 400)
      item = ""
    }
    BEGIN {
      n = split(tolower(ENVIRON["WORDS"]), raw, /[[:space:]]+/)
      for (i = 1; i <= n; i++) if (raw[i] != "") want[++total] = raw[i]
    }
    NR == 1 && $0 == "---" { front = 1; next }
    front { if ($0 == "---") front = 0; next }
    /^<!-- handoff-state / { next }
    /^(#|- |[0-9]+\. )/ { flush(); first = $0; start = NR }
    { if (item == "") { first = $0; start = NR } item = item " " $0 }
    END { flush() }
  ' "$1" | tail -10
}

find_item() {
  local mode in_done='' in_note=''
  for mode in all some; do
    in_done=$(search "$done_log" $mode) in_note=$(search "$note" $mode)
    [ -n "$in_done$in_note" ] && break
  done
  if [ -z "$in_done$in_note" ]; then
    echo "no match in the finished items nor in the note: check it on the machine"
    return
  fi
  [ "$mode" = some ] && echo "(partial matches: not every word was found)"
  [ -n "$in_done" ] && printf 'finished (newest last); answer from these, and ask the user before redoing one:\n%s\n' "$in_done"
  [ -n "$in_note" ] && printf 'in the note:\n%s\n' "$in_note"
  return 0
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
  size_warning
  echo "tmux: $(tmux ls -F '#S' 2>/dev/null | paste -sd, - | grep . || echo none)"
}

case $cmd in
  path)  echo "$note" ;;
  stamp) stamp_note; index_note; size_warning ;;
  done)  log_done ;;
  find)  find_item ;;
  check) check ;;
  open)  check; recent_done; note_index; [ -f "$note" ] && { echo "--- $note"; cat "$note"; } ;;
  *)     sed -n '2,23s/^# \{0,1\}//p' "$0" >&2; exit 2 ;;
esac
