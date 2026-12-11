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

One file per project, always overwritten, never accumulated:

```
<memory_dir>/pendientes-handoff.md
```

where `<memory_dir>` is this project's Claude memory folder. Derive it from the
working directory by replacing every `/` and `_` with `-`:

```bash
slug=$(printf '%s' "$PWD" | sed 's/[/_]/-/g')
mem="$HOME/.claude/projects/$slug/memory"
```

If that folder does not exist, find it instead of guessing - `ls ~/.claude/projects | grep`
on the project's folder name - and only create it if there is genuinely none.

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

### 2. Write the note

Frontmatter `type: project`, `name: pendientes-handoff`, and a description that says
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

Keep the note scoped to work in flight. A standing preference, a lasting decision or
an external pointer belongs in its own memory file of the proper type, not here - write
that one too, separately, if the session produced one.

### 3. Index it

Add one line to `MEMORY.md` if it is not already there, never a second one:

```bash
grep -q 'pendientes-handoff' "$mem/MEMORY.md" || printf '%s\n' \
  '- [Pendientes (handoff <date>)](pendientes-handoff.md) — <hook>' >> "$mem/MEMORY.md"
```

If the line exists, update its date and hook in place.

### 4. Hand back

Print the open items as a short numbered list - the user is about to lose the scroll,
so this is their last look at it - and say plainly that they can clear now.

**Say it, do not try it.** `/clear` is a built-in command of the CLI; it cannot be
invoked as a skill or run through a shell. Asking the user to type it is the honest
ending, and inventing a command that "clears the context" is not.

## Mode: open

1. Read `<memory_dir>/pendientes-handoff.md`. If there is none, say so and ask what to
   work on - do not reconstruct a handoff from the git log.
2. **Verify before presenting.** Re-run the checks the note recorded: a file may be gone,
   a branch merged, a job finished, a repo now clean. An item already done is dropped
   with one word, not presented as pending.
3. Present what survived as a short agenda, most consequential first, with the blocked
   items and their pending decisions last, batched into one question.
4. Rewrite the note as work proceeds, so a clear at any moment is safe. At minimum,
   rewrite it before the session ends.

If the note is older than about a week, say its date out loud: the user may have worked
on another machine since, and the note does not know that.

## What this skill does not do

- It does not clear, compact or trim the context window.
- It does not replace `claude-brain`: that searches every past session, this one carries
  a single live baton between two.
- It does not write code, fix the pending items, or start the next task. Saving the state
  and doing the work are different turns.
