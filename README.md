# Handoff

![Claude Code](https://img.shields.io/badge/Claude%20Code-skill-D97757?style=flat)
![Format](https://img.shields.io/badge/format-Markdown-083fa1?style=flat)
![Shell](https://img.shields.io/badge/shell-bash-4EAA25?style=flat&logo=gnubash&logoColor=white)
![Dependencies](https://img.shields.io/badge/dependencies-none-success?style=flat)
![Memory](https://img.shields.io/badge/storage-project%20memory-6f42c1?style=flat)
![License](https://img.shields.io/badge/license-MIT-blue?style=flat)

Clearing the context loses the thread, so people keep stale sessions alive instead — and pay for every
token of them. This skill writes the session's open state into project memory first, so clearing costs
nothing and the next session opens already knowing where the work stood.

```bash
# before you clear
/handoff

# next session
/handoff open        # or just: "what was pending?"
```

## How it works

```mermaid
flowchart LR
    subgraph S1["Session 1"]
        W[Work in flight] --> H["/handoff"]
        H --> C{Collect}
        C -->|conversation| D1[decisions, doubts]
        C -->|git status| D2[uncommitted work]
        C -->|tmux ls| D3[live jobs]
        C -->|paths| D4[files outside the project]
    end

    D1 & D2 & D3 & D4 --> N[("handoff-pending.md<br/>+ MEMORY.md line")]
    N -.->|survives the clear| R

    subgraph S2["Session 2"]
        R[Note loaded at start] --> F{Project changed<br/>since the stamp?}
        F -->|no| A[Agenda]
        F -->|yes| V{Verify what moved}
        V -->|still true| A
        V -->|already done| X[Dropped]
        A --> W2[Work resumes]
    end

    H -.->|"user types /clear"| S2
```

The note is an ordinary memory file, so the next session loads its index line on its own. No hook, no
daemon, nothing to install beyond the link.

## The two modes

| Mode | When | What it does |
|---|---|---|
| `save` (default) | about to clear, or stopping for the day | collects the state, verifies it against the machine, writes and stamps the note, prints the list, hands back |
| `open` | next session, or "what was pending?" | reads the note, **re-checks only what moved since it was saved**, presents what survived as an agenda; then updates the note as each item is finished |

## What goes in the note

Four sections, in this order — the third is the one most often left out and the one that saves the most:

1. **Open items**, each actionable alone: what, where, and the fact that makes it make sense. When the
   session knows how to do it, a short `how` too, signed with the model, the date, the commit and whether it was verified.
2. **Blocked**, with the decision needed and a recommendation.
3. **Done, so do not redo it** — stops the next session re-litigating settled work.
4. **Dead ends** — what was tried and why it failed.

<details>
<summary><b>Design notes</b></summary>

- **One file per project, always overwritten.** A pile of handoffs is a log, and a log is not read.
- **Pruned, not only overwritten.** "Done" and "Dead ends" lose an entry once the repo already tells it
  and no open item needs it. When the last item closes, the `MEMORY.md` line goes too, so the next session
  is not sent to an empty note.
- **The index line is written by the script**, in the same call that stamps the note.
- **Verify, don't trust the transcript.** The conversation is wrong about anything that moved after it
  was said: branches, jobs, files. The skill runs `git status`, `tmux ls` and path checks when writing
  the note.
- **Don't verify twice.** `save` stamps the note with the project's state: commit, working tree and
  position against the remote, or file dates when there is no git. `open` compares it with one command
  and skips the checks when nothing moved. Time alone would not do: a job can end in ten minutes, and a
  project can sit still for a week. Git-ignored files are not seen.
- **Trust the evidence, not the author.** A `how` that was run and whose files have not changed is followed
  as written; any other is a hint to check. The model that wrote it is recorded but does not decide: a
  smaller model that ran the command knows more than a larger one that guessed. What the user wrote is
  respected, or asked about when unclear.
- **Absolute paths only.** A bare filename in a note is worthless to a session with a different working
  directory.
- **It does not clear the context.** `/clear` is a built-in CLI command; it cannot be invoked by a skill
  or from a shell. The skill ends by asking the user to type it, which is the honest ending.
- **It is not a search tool.** `claude-brain` searches every past session; this carries a single baton
  between two.

</details>

## Install

As a plugin, inside Claude Code:

```text
/plugin marketplace add aavzpy2023/handoff
/plugin install handoff@aavzpy2023-handoff
```

Or clone it and link the skill, so that `git pull` updates it:

```bash
git clone https://github.com/aavzpy2023/handoff
mkdir -p ~/.claude/skills
ln -s "$PWD/handoff/skills/handoff" ~/.claude/skills/handoff
```

## License

MIT. See [LICENSE](LICENSE).
