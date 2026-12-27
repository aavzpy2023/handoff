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

has() { # name, text, wanted fixed string
  case $2 in *"$3"*) echo "ok   $1" ;; *) echo "FAIL $1: no '$3' in: $2"; fails=$((fails + 1)) ;; esac
}
hasnt() {
  case $2 in *"$3"*) echo "FAIL $1: '$3' in: $2"; fails=$((fails + 1)) ;; *) echo "ok   $1" ;; esac
}
fresh="$tmp/fresh"; mkdir -p "$fresh"
mem=$(dirname "$(bash "$script" path "$fresh")")
hs() { bash "$script" "$@" "$fresh" 2>&1; }
has "find: nothing logged yet" "$(hs find anything)" "no match"
has "done: works with no memory folder" "$(hs done first 'one thing')" "logged: - $today [first] one thing"
has "done: indexed" "$(cat "$mem/MEMORY.md")" "](handoff-done.md)"
printf '# note\n\n## Open items\n### [step-14] Export as CSV\nstill to be run\n### [figs] Draw the sales\nchart of the full year\n' > "$mem/handoff-pending.md"
out=$(hs done '[Step-14]' $'validated & "scored"\ncommit \\1 $x')
has "done: tag normalised, text kept on one line" "$out" "[step-14] validated & \"scored\" commit \\1 \$x"
has "done: warns when the note keeps the tag" "$out" "4:### [step-14]"
hasnt "done: silent about other tags" "$(hs done other 'x y')" "still in the note"
[ "$(grep -c 'handoff-done.md' "$mem/MEMORY.md")" = 1 ] && echo "ok   done: indexed once" || { echo "FAIL done index repeated"; fails=$((fails + 1)); }
printf -- '- 2026-01-01 [cut] no newline' >> "$mem/handoff-done.md"; hs done after 'z' >/dev/null
has "done: a missing final newline does not join lines" "$(tail -1 "$mem/handoff-done.md")" "- $today [after] z"
bash "$script" done 'two words' text "$fresh" >/dev/null 2>&1; [ $? = 2 ] && echo "ok   done: bad tag refused" || { echo "FAIL bad tag"; fails=$((fails + 1)); }
bash "$script" done only-a-tag >/dev/null 2>&1; [ $? = 2 ] && echo "ok   done: text required" || { echo "FAIL text required"; fails=$((fails + 1)); }
bash "$script" find ' ' "$fresh" >/dev/null 2>&1; [ $? = 2 ] && echo "ok   find: words required" || { echo "FAIL words required"; fails=$((fails + 1)); }
out=$(hs find 'STEP-14')
has "find: finished, any case" "$out" "[step-14] validated"
has "find: finished items say to ask before redoing" "$out" "ask the user before redoing"
has "find: also shows what the note keeps" "$out" "in the note:"
has "find: words spread over an item's lines" "$(hs find 'sales full')" "6: ### [figs]"
hasnt "find: every word found means no partial label" "$(hs find 'sales full')" "partial"
has "find: falls back to partial matches" "$(hs find 'sales unicorn')" "partial"
has "find: no match" "$(hs find 'unicorn')" "no match"
hasnt "find: the header is not searched" "$(hs find 'metadata')" "metadata:"
for i in 1 2 3 4 5 6 7 8 9 10 11 12; do hs done "n$i" "item $i" >/dev/null; done
out=$(hs open)
has "open: shows the latest finished items" "$out" "[n12] item 12"
hasnt "open: not the whole log" "$out" "[n2] item 2"
has "open: still prints the note" "$out" "## Open items"
hasnt "size: quiet under the limit" "$(hs stamp)" "size:"
has "size: stamp warns" "$(HANDOFF_MAX_KB=0 hs stamp)" "size:"
has "size: open warns" "$(HANDOFF_MAX_KB=0 hs open)" "size:"
hasnt "size: stamp does not promise a printed note" "$(HANDOFF_MAX_KB=0 hs stamp)" "printed below"
hasnt "size: check does not promise one either" "$(HANDOFF_MAX_KB=0 hs check)" "printed below"
has "size: open sends the reader to the end of the note" "$(HANDOFF_MAX_KB=0 hs open)" "read it to the end"

# The index is what makes a lost item visible when the note below it is cut. Only the
# index is examined: the note itself is printed under it, and holds every line anyway.
only_index() { printf '%s\n' "$1" | awk '/^--- [0-9]+ items/ { on = 1 } /^--- \// { on = 0 } on'; }
out=$(hs open)
has "index: counts the note's items" "$(only_index "$out")" "--- 2 items in the note"
has "index: lists them" "$(only_index "$out")" "### [figs] Draw the sales"
hasnt "index: not the body of an item" "$(only_index "$out")" "still to be run"
first=$(printf '%s\n' "$out" | grep -n -- '--- 2 items' | cut -d: -f1)
dump=$(printf '%s\n' "$out" | grep -n -- "--- $mem/handoff-pending.md" | cut -d: -f1)
[ -n "$first" ] && [ -n "$dump" ] && [ "$first" -lt "$dump" ] &&
  echo "ok   index: printed before the note, so a cut does not take it" ||
  { echo "FAIL index after the note: $first vs $dump"; fails=$((fails + 1)); }
printf '# note\n\n## Open items\n- [a] first\n- plain bullet, no tag\n- **[b]** bold tag\n- see [[a-memory]] for the rest\n' > "$mem/handoff-pending.md"
out=$(only_index "$(hs open)")
has "index: a bullet item counts too" "$out" "--- 2 items in the note"
has "index: a bold tag is an item" "$out" "- **[b]** bold tag"
hasnt "index: a bullet without a tag is not an item" "$out" "plain bullet"
hasnt "index: a wikilink is not a tag" "$out" "a-memory"
printf '# note\n\nnothing is pending\n' > "$mem/handoff-pending.md"
hasnt "index: quiet when the note has no tagged item" "$(hs open)" "items in the note"

[ "$fails" = 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
