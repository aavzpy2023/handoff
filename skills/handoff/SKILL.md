---
name: handoff
description: Write the session's open state into project memory as a handoff note so the context can be cleared without losing the thread, and reopen from that note in the next session. Use it when the user is about to clear the context, asks to write down what is left, wants a checkpoint or a handoff before stopping, or starts a session asking what was pending - "/handoff", "anota lo que queda", "voy a hacer clear", "guarda el estado antes de limpiar", "qué quedó pendiente", "retoma lo pendiente". Not for saving a durable preference or decision (that is an ordinary memory write), and not for recalling arbitrary past sessions (that is claude-brain).
---

# Handoff

Closes a session without losing it, and opens the next one already knowing where
it stood. The context window is cleared by the user, not by this skill: what this
skill does is make clearing safe.

## Two modes

Pick from how the skill was called:

- **save** (default) - the user is about to clear, or wants the state written down.
  Called with no argument, or with anything that means "write it down".
- **open** - the user asks what was pending, or to pick up where they left off.
  Also the right mode when the session opens and the handoff note's own date is
  recent: read it before proposing any work.

## Where the note lives

**One note per project, always overwritten, never accumulated.**
A session that touches several repos writes one note per repo — each note holds only
the work done in that repo, nothing from the others.

Derive the memory folder from the repo root (not the CWD, in case the shell is in a
subdirectory):

```bash
repo=$(git -C "$PWD" rev-parse --show-toplevel 2>/dev/null || echo "$PWD")
slug=$(printf '%s' "$repo" | sed 's/[/_]/-/g')
mem="$HOME/.claude/projects/$slug/memory"
```

For every other repo touched during the session, derive its `mem` the same way from
its own root.

If a folder does not exist, find it instead of guessing — `ls ~/.claude/projects | grep`
on the repo's folder name — and only create it if there is genuinely none.

The note is an ordinary memory file, so the next session loads its index line
automatically. That is the whole mechanism: no hook, no daemon.

## Mode: save

### 1. Collect the state, do not invent it

From the conversation: what was asked, what is done, what is half-done, what was
decided and why, and every question left unanswered. Then check the machine, because
the conversation lies about the parts that moved:

- uncommitted work in every repository touched this session (`git status --porcelain`),
  and whether its branch is ahead of its remote (`git rev-list --left-right --count`);
- long-running jobs still alive (`tmux ls`) with their session name and log path;
- background tasks, servers or watchers started this session, and how to stop them;
- files written outside the project (scratchpad paths, backups, patches), each as a
  full absolute path, since a bare filename is worthless next session.

A pending item with no verification is a guess. Check it or write it as a doubt.

### 2. Split the work by repo, then write one note per repo

Before writing anything, group every pending item by the repo it belongs to.
An item belongs to the repo where the fix is executed, not to the repo where the
symptom was noticed. A cross-repo item (fix touches two repos) goes to the repo
that owns the change; the other may carry a one-line mention: "see `<other-repo>`".

For each repo that has items, write `<mem>/handoff-pending.md`:

Frontmatter `type: project`, `name: handoff-pending`, and a description that says
when it was written. Body, in this order:

1. **Open items**, each one actionable on its own: what to do, where, and the one fact
   that makes it make sense. Absolute paths, exact commands, real branch names.
2. **Blocked or waiting on the user**, with the decision that is needed and the
   recommendation, so the next session can present it in one question.
3. **Done, so do not redo it** - short. This is what stops the next session from
   re-litigating settled work, and it is the half most often left out.
4. **Dead ends**, when something was tried and rejected: what, and why it failed.
   Cheaper to write one line than to have the next session rediscover it.

Convert every relative date to an absolute one ("tomorrow" is meaningless to a reader
a week later). Link related memories with `[[name]]`.

Keep each note scoped to that repo's work in flight. A standing preference, a lasting
decision or an external pointer belongs in its own memory file of the proper type, not
here — write that one too, separately, if the session produced one.

### 3. Index it — in each repo's MEMORY.md

For every repo that received a note, add or update one line in that repo's `MEMORY.md`:

```bash
grep -q 'handoff-pending' "$mem/MEMORY.md" || printf '%s\n' \
  '- [Pending (handoff <date>)](handoff-pending.md) — <hook>' >> "$mem/MEMORY.md"
```

If the line exists, update its date and hook in place. Never add a second line.

### 4. Hand back

Print the open items as a short numbered list - the user is about to lose the scroll,
so this is their last look at it - and say plainly that they can clear now.

**Say it, do not try it.** `/clear` is a built-in command of the CLI; it cannot be
invoked as a skill or run through a shell. Asking the user to type it is the honest
ending, and inventing a command that "clears the context" is not.

## Mode: open

Derive `mem` from the current repo root (same formula as in save mode).

1. Read `<mem>/handoff-pending.md`. If there is none, say so and ask what to work on —
   do not reconstruct a handoff from the git log. If the user wants to see another
   repo's pending items, they open a session from that repo.
2. **Verify before presenting.** Re-run the checks the note recorded: a file may be gone,
   a branch merged, a job finished, a repo now clean. An item already done is dropped
   with one word, not presented as pending.
3. Present what survived as a short agenda, most consequential first, with the blocked
   items and their pending decisions last, batched into one question.
4. Rewrite the note as work proceeds, so a clear at any moment is safe. At minimum,
   rewrite it before the session ends — splitting by repo if the session touched more
   than one.

If the note is older than about a week, say its date out loud: the user may have worked
on another machine since, and the note does not know that.

## What this skill does not do

- It does not clear, compact or trim the context window.
- It does not replace `claude-brain`: that searches every past session, this one carries
  a single live baton between two.
- It does not write code, fix the pending items, or start the next task. Saving the state
  and doing the work are different turns.
