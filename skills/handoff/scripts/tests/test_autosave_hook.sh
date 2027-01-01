#!/usr/bin/env bash
# Tests for autosave_hook.py, on made-up transcripts in a temporary folder.
set -u
hook="$(cd "$(dirname "$0")/.." && pwd)/autosave_hook.py"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
export TMPDIR="$tmp" CLAUDE_CONFIG_DIR="$tmp/config"
mkdir "$CLAUDE_CONFIG_DIR"
limit() { bash "$(dirname "$hook")/handoff_state.sh" limit "$@"; }
unset HANDOFF_AUTOSAVE_TOKENS HANDOFF_AUTOSAVE_STEP
fails=0
t="$tmp/t.jsonl"

prompt() { printf '{"type":"user","message":{"content":"%s"}}\n' "$1" >> "$t"; }
reply() { printf '{"type":"assistant","message":{"usage":{"input_tokens":2,"cache_read_input_tokens":%s}}}\n' "$1" >> "$t"; }
tool_result() { echo '{"type":"user","message":{"content":[{"type":"tool_result","content":"x"}]}}' >> "$t"; }
stop() { # [stop_hook_active]
  printf '{"session_id":"s1","transcript_path":"%s","stop_hook_active":%s}' "$t" "${1:-false}" | python3 "$hook"
}
asks() { case $2 in *'"decision": "block"'*"${3:-}"*) echo "ok   $1" ;; *) echo "FAIL $1: $2"; fails=$((fails + 1)) ;; esac; }
quiet() { [ -z "$2" ] && echo "ok   $1" || { echo "FAIL $1: $2"; fails=$((fails + 1)); }; }

prompt task; reply 174000
quiet "under the limit" "$(stop)"
prompt task; reply 180000; tool_result; reply 190000
asks "past the limit, with the size" "$(stop)" "190k tokens"
reply 200000
quiet "never twice in a turn" "$(stop true)"
prompt question; reply 215000
quiet "a short turn after the save, counted from its end" "$(stop)"
prompt task; reply 221000
asks "again after enough new work" "$(stop)" "last saved at 200k"
prompt '<command-name>/ho</command-name> <command-args>save</command-args>'; reply 260000; tool_result; reply 262000
quiet "the user typed the save" "$(stop)"
prompt question; reply 265000
quiet "a typed save counts as a save" "$(stop)"
prompt '<command-name>/handoff</command-name> <command-args>open</command-args>'; reply 290000
asks "opening a note is not saving it" "$(stop)"
prompt task; reply 60000
quiet "after a compaction" "$(stop)"
prompt task; reply 176000
asks "past the limit again after a compaction" "$(stop)" "Before stopping"
echo '{"type":"assistant","isSidechain":true,"message":{"usage":{"input_tokens":900000}}}' >> "$t"
quiet "a subagent's context is not counted" "$(stop)"
rm -rf "$tmp"/handoff-autosave-*
quiet "0 turns it off" "$(HANDOFF_AUTOSAVE_TOKENS=0 stop)"
asks "the limit can be changed" "$(HANDOFF_AUTOSAVE_TOKENS=100000 stop)"
says() { case $2 in *"$3"*) echo "ok   $1" ;; *) echo "FAIL $1: $2"; fails=$((fails + 1)) ;; esac; }
rm -rf "$tmp"/handoff-autosave-*
says "the default limit" "$(limit)" "175000 tokens (default)"
says "the variable is reported" "$(HANDOFF_AUTOSAVE_TOKENS=90000 limit)" "90000 tokens (from HANDOFF"
says "a saved limit" "$(limit 200K)" "200000 tokens (set with limit)"
quiet "a raised limit holds in an open session" "$(stop)"
quiet "the saved limit wins over the variable" "$(HANDOFF_AUTOSAVE_TOKENS=100000 stop)"
limit 100000 > /dev/null
asks "a lowered limit acts at the next stop" "$(stop)"
for bad in 100 5k 0 abc -5k 1.5k k 08k 99999999999999999999k; do
  limit "$bad" > /dev/null 2>&1; says "limit $bad is refused" "$?" 2
done
says "a refused limit changes nothing" "$(limit)" "100000 tokens"
rm -rf "$tmp"/handoff-autosave-*
says "off" "$(limit off)" "limit: off"
quiet "off is silent" "$(stop)"
says "back to the default" "$(limit default)" "175000 tokens (default)"
asks "the default acts again" "$(stop)"
rm -rf "$tmp"/handoff-autosave-*
echo nonsense > "$CLAUDE_CONFIG_DIR/handoff-autosave-tokens"
asks "a damaged file falls back to the default" "$(stop)"
rm -f "$CLAUDE_CONFIG_DIR/handoff-autosave-tokens"
quiet "a missing transcript is silent" "$(echo '{"session_id":"s1","transcript_path":"/none"}' | python3 "$hook" 2>&1)"
quiet "a broken payload is silent" "$(echo nonsense | python3 "$hook" 2>&1)"

[ "$fails" = 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
