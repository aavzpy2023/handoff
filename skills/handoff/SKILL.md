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

The commands below carry the full path of this skill's folder; if one shows a variable instead, put there the folder
that contains this `SKILL.md`. Run each as written, in a call of its own: with a variable in it, or joined to other
commands, Claude Code cannot match it to a permission already given and asks the user again. The script derives the
note's path from the repo root (or from the folder itself when there is no git); `<mem>`
is the folder that holds the note:

```bash
bash ${CLAUDE_SKILL_DIR}/scripts/handoff_state.sh path [dir]
```

For every other repo touched during the session, pass that repo as `dir`.

If a folder does not exist, find it instead of guessing — `ls ~/.claude/projects | grep`
on the repo's folder name — and only create it if there is genuinely none.

The note is an ordinary memory file, so the next session loads its index line
automatically. That is the whole mechanism: no hook, no daemon.

## Mode: save

### 1. Collect the state, do not invent it

From the conversation: what was asked, what is done, what is half-done, what was
decided and why, and every question left unanswered.

If this session already saved or opened the note, run `handoff_state.sh check` first.
On `same`, skip the checks below and add only what the conversation brought since.
Otherwise check the machine, because the conversation lies about the parts that moved:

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
   Add the method when this session knows it (see "The method of an item").
2. **Blocked or waiting on the user**, with the decision that is needed and the
   recommendation, so the next session can present it in one question.
3. **Done, so do not redo it** - short. This is what stops the next session from
   re-litigating settled work, and it is the half most often left out.
4. **Dead ends**, when something was tried and rejected: what, and why it failed.
   Cheaper to write one line than to have the next session rediscover it.

**Prune as you write**, or the last two sections grow until they cost more than they save:

- Drop a "Done" entry once git or the project's files already show it and no open item
  depends on it. Being committed is not enough on its own: keep what the repo does not
  tell, such as a decision the user settled or a question already answered.
- Drop a dead end when the topic it belongs to is closed. If the lesson outlives the
  topic, move it to its own memory file.

Convert every relative date to an absolute one ("tomorrow" is meaningless to a reader
a week later). Link related memories with `[[name]]`.

Keep each note scoped to that repo's work in flight. A standing preference, a lasting
decision or an external pointer belongs in its own memory file of the proper type, not
here — write that one too, separately, if the session produced one.

#### The method of an item

This session has the context loaded; the next one would spend tokens rebuilding it. When you
know how an open item should be done, leave it under the item:

```markdown
- how: edit `/abs/path/x.py::load`, then run `make test`; caching in `y.py` fails because ...
- by: <your exact model ID>, <YYYY-MM-DD>, commit <short HEAD>; verified: yes|no
```

- `how` is 2 to 4 lines: exact files, the command, what was tried and failed. Skip both lines
  when the method is obvious or unknown; an invented one costs more than none.
- `verified: yes` only if this session ran those commands or steps and saw them work. Having
  read the code is `no`.
- Without git, leave the commit out.
- Carrying an item over, keep its `by` line as it is. Sign again only if you change the `how`
  or verify it yourself.
- Never sign what the user wrote or dictated as a method: record it as "the user asked for ...".

### 3. Stamp and index it

Last write to each note, once its content is final, for every repo that received one:

```bash
bash ${CLAUDE_SKILL_DIR}/scripts/handoff_state.sh stamp --hook '<what is pending, one line>' [dir]
```

It records the date and the state of the project in the note, so `open` can tell whether
anything moved, and writes the note's line in that repo's `MEMORY.md`. Never edit that line
by hand. Stamp only a note that matches the machine: the stamp is what lets the next
session skip the verification.

**Nothing open and nothing blocked:** pass `--hook ''`. The line goes away, so the next
session is not sent to a note with no work in it; the note itself stays, and the next
`stamp` with a hook brings the line back.

### 4. Hand back

Print the open items as a short numbered list - the user is about to lose the scroll,
so this is their last look at it - and say plainly that they can clear now.

**Say it, do not try it.** `/clear` is a built-in command of the CLI; it cannot be
invoked as a skill or run through a shell. Asking the user to type it is the honest
ending, and inventing a command that "clears the context" is not.

## Mode: open

1. Run `bash ${CLAUDE_SKILL_DIR}/scripts/handoff_state.sh open`. One call prints the verdict, what
   changed, the live tmux sessions and the note. If there is no note, say so and ask what
   to work on — do not reconstruct a handoff from the git log. If the user wants to see
   another repo's pending items, they open a session from that repo.
2. **Verify only what the verdict asks for.** The saving is here: the note was checked
   against the machine when it was written.

   | Verdict | What to verify |
   |---|---|
   | `same` | nothing; present the note as it is |
   | `old` (unchanged, saved over 24 h ago) | only items that depend on something outside the project: a PR, a remote server, a file elsewhere |
   | `changed` | only the items that touch the listed files or commits |
   | `unknown` (no stamp) | every item, as the note recorded it |

   Whatever the verdict, compare the jobs named in the note with the `tmux` line already
   printed. The script does not see git-ignored files: if an item rests on one, check that
   file when the item is started. An item already done is dropped with one word, not
   presented as pending.
3. Present what survived as a short agenda, most consequential first, with the blocked
   items and their pending decisions last, batched into one question.
4. **When an item is started, decide how far to trust its `how`.** Trust comes from evidence,
   not from which model signed it; the model's name is only a record.

   | The item says | What to do |
   |---|---|
   | an instruction from the user, or a method with no `by` line | respect it; if it is ambiguous or contradicts the rest, ask, never ignore it |
   | `verified: yes`, and its files have not changed | follow it as written, without working it out again |
   | `verified: no`, or its files changed | a hint: check its paths and commands first, follow it if they hold, leave it if you find something better, and say why |

   Files unchanged means `git diff --stat <commit> -- <files>` prints nothing. If it fails,
   there is no commit, or git does not track a file, count them as changed. The user can edit a signed item without touching
   its signature, so a `how` that contradicts its own item is a question for the user.
5. **Checkpoint each finished item, in the same turn that finishes it**, so a clear at any
   moment is safe without asking for a `save`. Edit only that item's lines (move it to
   "Done", add what it left open, drop the entries that closing it made prunable) and run
   `stamp`, together with the turn's last commands when possible. Plain `stamp` keeps the
   index line's hook and updates its date; pass `--hook` when the hook named the finished
   item, and `--hook ''` when it was the last one, open or blocked. No new round of checks, no full rewrite, no checkpoint after a turn that
   finished nothing. Another repo's items go to that repo's note.

If the note is older than about a week, say its date out loud: the user may have worked
on another machine since, and the note does not know that.

## What this skill does not do

- It does not clear, compact or trim the context window.
- It does not replace `claude-brain`: that searches every past session, this one carries
  a single live baton between two.
- It does not write code, fix the pending items, or start the next task. Saving the state
  and doing the work are different turns.
