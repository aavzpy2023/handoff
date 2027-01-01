#!/usr/bin/env python3
"""Optional Stop hook: past a context size, have Claude save the handoff note in the turn
that finishes the task, while the conversation is still in the prompt cache.

It asks once when the context passes the limit, and again only after HANDOFF_AUTOSAVE_STEP
(20000) more tokens, so short turns cost nothing. The limit is the one saved by
`handoff_state.sh limit`, else HANDOFF_AUTOSAVE_TOKENS, else 175000; 0 turns it off.
Silent on any error: a reminder is never worth a broken reply.
"""
import json
import os
import re
import sys
import tempfile
from pathlib import Path

USAGE = ("input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens", "output_tokens")
SAVE_COMMAND = re.compile(r"<command-name>/(?:handoff:)?(?:ho|handoff)</command-name>")
OPEN_ARGS = re.compile(r"<command-args>\s*open\b")

ASK = """[handoff autosave] The context is at {now}k tokens. The task of this turn is finished: do not redo or extend it. \
{scope}

Use the `handoff` skill, mode save (follow it directly if it is already loaded), so that the user can clear without asking for it.
- Write from what this conversation already holds. Do not re-read project files; run only the state checks the skill asks for, batched in few calls.
- If this turn already updated the note, add only what it lacks: decisions, half-done work, questions without an answer.
- If this turn ended with a question to the user, save it as waiting on the user and repeat it at the end.
- If nothing is open, write no note: say so in one line.
Close with the open items as a short list and that they can clear now. Do not repeat the answer you already gave."""
FIRST = "Before stopping, leave its open state written down."
AGAIN = "The note was last saved at {then}k: bring it up to date with what happened since, nothing else."


def read_limit() -> int:
    # Read at every turn, so that a new limit also reaches the sessions already open.
    config = Path(os.environ.get("CLAUDE_CONFIG_DIR") or Path.home() / ".claude")
    try:
        return int((config / "handoff-autosave-tokens").read_text())
    except (OSError, ValueError):
        return int(os.environ.get("HANDOFF_AUTOSAVE_TOKENS") or 175_000)


def read_turn(transcript: Path) -> tuple[int, str]:
    """Context size at the last reply, and the prompt that started the turn."""
    tokens = 0
    for raw in reversed(transcript.read_bytes().split(b"\n")):
        if b'"assistant"' not in raw and b'"user"' not in raw:
            continue
        try:
            record = json.loads(raw)
        except ValueError:
            continue
        if record.get("isSidechain") or record.get("isMeta"):
            continue
        message = record.get("message") or {}
        if record.get("type") == "assistant" and not tokens:
            usage = message.get("usage") or {}
            tokens = sum(usage.get(k) or 0 for k in USAGE)
        elif record.get("type") == "user":
            content = message.get("content")
            if isinstance(content, str):
                return tokens, content
            blocks = [b for b in content or [] if isinstance(b, dict)]
            if not any(b.get("type") == "tool_result" for b in blocks):
                return tokens, " ".join(b.get("text") or "" for b in blocks)
    return tokens, ""


def decide(payload: dict, limit: int, step: int, state_dir: Path) -> str | None:
    session, transcript = payload.get("session_id"), payload.get("transcript_path")
    if not (limit and session and transcript):
        return None
    tokens, prompt = read_turn(Path(transcript))
    state = state_dir / re.sub(r"[^A-Za-z0-9-]", "-", session)
    saved = int(state.read_text()) if state.exists() else 0
    if tokens < limit:
        state.unlink(missing_ok=True)  # after a compaction the count starts again
        return None

    def remember() -> None:
        state_dir.mkdir(parents=True, exist_ok=True)
        state.write_text(str(tokens))

    if payload.get("stop_hook_active"):
        if saved:
            remember()  # the save itself grew the context; count from its end
        return None
    if SAVE_COMMAND.search(prompt) and not OPEN_ARGS.search(prompt):
        remember()
        return None
    if saved and tokens - saved < step:
        return None
    remember()
    scope = AGAIN.format(then=saved // 1000) if saved else FIRST
    return json.dumps({"decision": "block", "reason": ASK.format(now=tokens // 1000, scope=scope)})


def main() -> None:
    try:
        out = decide(
            json.load(sys.stdin),
            read_limit(),
            int(os.environ.get("HANDOFF_AUTOSAVE_STEP") or 20_000),
            Path(tempfile.gettempdir()) / f"handoff-autosave-{Path.home().name}",
        )
        if out:
            print(out)
    except Exception:
        pass


if __name__ == "__main__":
    main()
