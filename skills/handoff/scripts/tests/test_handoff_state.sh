#!/usr/bin/env bash
# Run: bash skills/handoff/scripts/tests/test_handoff_state.sh
set -u
script=$(cd "$(dirname "$0")/.." && pwd)/handoff_state.sh
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
export CLAUDE_CONFIG_DIR="$tmp/claude" GIT_CONFIG_GLOBAL=/dev/null
fails=0

expect() { # name, wanted verdict, dir
  local got
  got=$(bash "$script" check "$3" | sed -n 's/^verdict: \([a-z]*\).*/\1/p')
  if [ "$got" = "$2" ]; then echo "ok   $1"; else echo "FAIL $1: wanted $2, got $got"; fails=$((fails + 1)); fi
}
new_note() { local n; n=$(bash "$script" path "$1"); mkdir -p "$(dirname "$n")"; echo "# note" > "$n"; }
age_note() { # shift the stamp's epoch back 48 hours
  local n; n=$(bash "$script" path "$1")
  sed "s/epoch=[0-9]*/epoch=$(( $(date +%s) - 172800 ))/" "$n" > "$tmp/n" && cat "$tmp/n" > "$n"
}

repo="$tmp/my repo_1.0"; mkdir -p "$repo/sub"; git -C "$repo" init -q
commit() { git -C "$repo" add -A && git -C "$repo" -c user.name=t -c user.email=t@t commit -qm "$1"; }
echo a > "$repo/a"; commit one
expect "git: no note" none "$repo"
new_note "$repo"; expect "git: note without stamp" unknown "$repo"
bash "$script" stamp "$repo" >/dev/null; expect "git: untouched" same "$repo"
expect "git: from a subdirectory" same "$repo/sub"
age_note "$repo"; expect "git: untouched but old" old "$repo"
echo b > "$repo/a"; expect "git: tracked edit" changed "$repo"
bash "$script" stamp "$repo" >/dev/null; echo c > "$repo/a"
expect "git: second edit to an already dirty file" changed "$repo"
bash "$script" stamp "$repo" >/dev/null; commit two; expect "git: commit" changed "$repo"
bash "$script" stamp "$repo" >/dev/null; echo x > "$repo/new"; expect "git: untracked file" changed "$repo"
bash "$script" stamp "$repo" >/dev/null; bash "$script" stamp "$repo" >/dev/null
n=$(grep -c 'handoff-state' "$(bash "$script" path "$repo")")
[ "$n" = 1 ] && echo "ok   one stamp per note" || { echo "FAIL stamps: $n"; fails=$((fails + 1)); }

plain="$tmp/plain"; mkdir -p "$plain/d"; echo a > "$plain/d/a"; echo b > "$plain/d/b"
new_note "$plain"; sleep 1.1
bash "$script" stamp "$plain" >/dev/null; expect "files: untouched" same "$plain"
sleep 1.1; echo c > "$plain/d/a"; expect "files: edit" changed "$plain"
sleep 1.1; bash "$script" stamp "$plain" >/dev/null; sleep 1.1
rm "$plain/d/b"; expect "files: deletion" changed "$plain"

index="$(dirname "$(bash "$script" path "$repo")")/MEMORY.md"
today=$(date +%F)
line() { printf -- '- [Pending (handoff %s)](handoff-pending.md) — %s' "$1" "$2"; }
index_is() { # name, wanted content
  if [ "$(cat "$index" 2>/dev/null)" = "$2" ]; then echo "ok   $1"
  else echo "FAIL $1: got"; cat "$index"; fails=$((fails + 1)); fi
}
stamp() { bash "$script" stamp "$@" >/dev/null; }
stamp "$repo"; [ ! -e "$index" ] && echo "ok   index: not created without a hook" || { echo "FAIL index created"; fails=$((fails + 1)); }
stamp --hook 'first' "$repo"; index_is "index: created" "$(line "$today" first)"
printf -- '- [A](a.md) — x\n%s\n- [B](b.md) — y\n' "$(line '2020-01-01 17:31' 'old hook')" > "$index"
stamp "$repo"; index_is "index: no hook given, only the date moves" "- [A](a.md) — x
$(line "$today" 'old hook')
- [B](b.md) — y"
stamp --hook 'a & b \1 \n "c" / $d' "$repo"; index_is "index: replaced in place, special characters kept" "- [A](a.md) — x
$(line "$today" 'a & b \1 \n "c" / $d')
- [B](b.md) — y"
line 2020-01-01 duplicate >> "$index"; stamp --hook one "$repo"
[ "$(grep -c handoff-pending "$index")" = 1 ] && echo "ok   index: duplicates collapse" || { echo "FAIL index duplicates"; fails=$((fails + 1)); }
stamp --hook '' "$repo"; index_is "index: empty hook removes the line" "- [A](a.md) — x
- [B](b.md) — y"
(cd "$repo" && stamp --hook back); index_is "index: added back, dir defaults to the cwd" "- [A](a.md) — x
- [B](b.md) — y
$(line "$today" back)"

[ "$fails" = 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
