<div align="center">

# 🤝 Handoff

### Clear the context. Keep the thread.

A Claude Code skill that writes down where the work stands before you clear,
and opens the next session already knowing it.

![Claude Code](https://img.shields.io/badge/Claude%20Code-skill-D97757?style=flat)
![Shell](https://img.shields.io/badge/shell-bash-4EAA25?style=flat&logo=gnubash&logoColor=white)
![Dependencies](https://img.shields.io/badge/dependencies-none-success?style=flat)
[![tests](https://github.com/aavzpy2023/handoff/actions/workflows/tests.yml/badge.svg)](https://github.com/aavzpy2023/handoff/actions/workflows/tests.yml)
![License](https://img.shields.io/badge/license-MIT-blue?style=flat)

```text
/plugin marketplace add aavzpy2023/handoff
/plugin install handoff@aavzpy2023-handoff
```

<sub>You need [Git](https://git-scm.com/downloads) installed: Claude Code uses it to download the plugin. Your own projects do not have to use it.</sub>

<img src="assets/demo.gif" alt="A task with only its tests left, after a 500k-token conversation: /handoff save lists what is still open, numbered, /clear empties the conversation, /handoff open shows the same list at 7k, and the task is finished" width="820">

<sub>Illustrative session: the wording is Claude's, so yours will differ. The meter counts the conversation only, not what
Claude Code loads in every session. The 7k after reopening was measured in real sessions; it grows with the note.</sub>

</div>

---

## Why

Clearing the context loses the thread, so people keep stale sessions alive instead, and pay for every token of them.
With the open work saved in the project's memory, clearing is safe and a fresh session starts from a short note
instead of a long conversation.

**You do not have to wait for a new task.** The usual advice is to clear between tasks, because clearing in the middle
of one loses the half-done part. The note keeps that part: what is done, the next step and what was already ruled out.
So when one task has run long, save, clear and carry on with it.

It pays off in long sessions. Saving and reopening cost tokens too, so in a short one just keep going.

## Use

| When | Type | What happens |
|---|---|---|
| When a task has run long, before you clear, or at the end of the day | `/handoff save`, or just `/handoff` | Claude collects what is open, checks it against your machine and saves one note |
| In the next session | `/handoff open`, or *"what was pending?"* | It reads the note, checks again **only what moved**, and gives you a short agenda |

| At any moment | *"is X already done?"* | It searches the finished items first, instead of checking everything again |

It answers in your language. Typing `/clear` is still up to you: no skill can do it.

## What it writes

The **note** holds only what is open. It is short, and `open` reads all of it:

```markdown
## Open items
### [dup-webhooks] Test for duplicate webhooks, in `/code/shop/tests/test_webhooks.py`
The handler already ignores repeats.
- how: copy the fixture of `test_retry`, send the same event id twice, then `make test`
- by: claude-opus-5-5, 2026-12-18, commit 4be12c0; verified: no

## Waiting on the user
- [retention] Keep failed events 30 or 90 days? Recommended: 30, it covers the refund window.
```

The **done log** holds the rest, one line each. It is searched, not read, so it can grow for months:

```markdown
- 2026-12-17 [retry-key] decided: retries use the provider's event id as the key
- 2026-12-17 [dedup-time] rejected: deduplicating by timestamp, two real events can share one
- 2026-12-18 [retries] retries with backoff; commit 4be12c0
```

It is the half most often left out, and it stops the next session from going over settled work.

## How it works

```mermaid
flowchart LR
    subgraph S1["Session 1"]
        W[Work in flight] --> H["/handoff"]
        H --> C{Collect<br/>and check}
        C --> D1[decisions and doubts]
        C --> D2[uncommitted work]
        C --> D3[live tmux jobs]
        C --> D4[files outside the project]
    end

    D1 & D2 & D3 & D4 --> N[("note:<br/>what is open")]
    W -->|item finished| L[("done log:<br/>one line each")]
    N -.->|survives /clear| R

    subgraph S2["Session 2"]
        R["/handoff open"] --> F{Anything moved<br/>since the note?}
        F -->|no| A[Agenda]
        F -->|yes| V[Check only that] --> A
        A --> W2[Work resumes]
    end
    L -.->|searched when asked<br/>if something is done| W2
```

Both are ordinary Claude Code memory files, so the next session sees their lines in the index on its own. No
daemon, no service, and no hook unless you want the automatic save below.

- **Checked, not guessed.** The conversation is wrong about anything that moved after it was said. Branches, jobs and
  paths are read from the machine when the note is written.
- **Not checked twice.** The note is stamped with the state of the project. If nothing moved, `open` goes straight to
  the agenda.
- **One note per project, always overwritten.** What is finished leaves it for the done log, so the note never says that
  something is both running and finished.

<details>
<summary><b>Design notes</b></summary>

- **The stamp** holds the commit, the working tree and the position against the remote, or file dates when there is no
  git. Time alone would not do: a job can end in ten minutes, and a project can sit still for a week. Git-ignored files
  are not seen.
- **Two files, because they are read differently.** With everything in one, a real note reached 126 KB: it was cut when
  printed, and it still listed finished work as open, so each session checked it again. The script now warns past 12 KB
  (`HANDOFF_MAX_KB` changes it).
- **Tags tie them together.** `handoff_state.sh done` logs an item and shows the lines of the note that still carry its
  tag; `find` searches both files. The log only grows: a change is a new line, and the newest one counts.
- **An index before the note, so a lost item shows up.** `open` prints the count and the first line of every item ahead
  of the note itself. A warning about size is easy to pass over, and a note that is cut, or merely long, loses its last
  items in silence; a count that does not match the agenda is not silent.
- **Nothing open, nothing announced.** When the last item closes, the note's line in `MEMORY.md` goes too, so the next
  session is not sent to an empty note.
- **Trust the evidence, not the author.** A `how` that was run and whose files have not changed is followed as written;
  any other is a hint to check. The model that wrote it is recorded but does not decide. What the user wrote is
  respected, or asked about when unclear.
- **Updated as you go.** After `open`, each finished item is moved to the done log in the same turn, so you can clear at any
  moment.
- **Absolute paths only.** A bare filename is worthless to a session with a different working directory.

</details>

## Save by itself in long sessions (optional)

With this hook, when a task ends and the context is past 175k tokens, Claude saves the note in that same turn. You only
type `/clear`. Saving right then is also cheaper than coming back later to ask for it, when the conversation may have left
the prompt cache and has to be read again in full.

It needs Python 3 and the skill linked as shown in the next section. Add it to `~/.claude/settings.json`:

```json
{
  "hooks": {
    "Stop": [
      { "hooks": [{ "type": "command", "command": "python3 ~/.claude/skills/handoff/scripts/autosave_hook.py", "timeout": 10 }] }
    ]
  }
}
```

Change the size whenever the work changes, without restarting anything:

| You type | What happens |
|---|---|
| `/handoff limit 100k` | Saves past 100k, in every project of this computer, until you change it |
| `/handoff limit` | Shows the current size |
| `/handoff limit off` | Stops saving by itself |
| `/handoff limit default` | Goes back to 175k |

Use a lower one if your model's window is 200k: it may compact the conversation before 175k. After the first save it asks
again only when the context has grown by 20k more, so short questions do not trigger it. Two environment variables set the
starting values: `HANDOFF_AUTOSAVE_TOKENS` and `HANDOFF_AUTOSAVE_STEP`.

## Install without the plugin

With [Git](https://git-scm.com/downloads) installed, clone it and link the skill, so that `git pull` updates it:

```bash
git clone https://github.com/aavzpy2023/handoff
mkdir -p ~/.claude/skills
ln -s "$PWD/handoff/skills/handoff" ~/.claude/skills/handoff
ln -s "$PWD/handoff/skills/ho" ~/.claude/skills/ho   # optional: /ho save, /ho open
```

`/ho` is a short alias of `/handoff`. With the plugin it carries the plugin's prefix, `/handoff:ho`.

Run its tests with `bash handoff/skills/handoff/scripts/tests/test_handoff_state.sh` and `test_autosave_hook.sh`, in the
same folder.

## Works well with

| | | |
|---|---|---|
| 🤝 | **Handoff** | Carries the open work from one session to the next |
| 🧠 | [**ClaudeBrain**](https://github.com/aavzpy2023/ClaudeBrain) | Archives every session word for word, and finds any of them later |
| 🔗 | [**claude-skills-sync**](https://github.com/aavzpy2023/claude-skills-sync) | Keeps your skills installed and up to date on every computer |

## License

[MIT](LICENSE)
