# Continuity: handoff, auto-compact, resume

**After finishing the allotted task or batch, if more authorized work remains and the context is large,
compact and continue without being asked again** (when the user asked for a continuing run at intake).
If nothing authorized remains, report and stop.

An agent cannot run `/compact` in its own session: it is a user command, and nothing the agent planned
after it is guaranteed. An external process types it.

## Sequence

1. Finish the batch: merged, checked, servers stopped, checkouts removed, work committed.
2. Write the handoff from [the template](../templates/handoff.md) to
   `~/.local/state/omp-compact/handoff.md`. Assume the reader remembers nothing. Quote the user's words.
3. Write a one-line prompt file that says to read the handoff and continue:
   `Continue the run: read /home/wils/.local/state/omp-compact/handoff.md and do what it says.`
4. Record durable facts where they belong (`~/Docs/`, `<repo>/.omp/skills/`) before compacting.
5. No background job, service or agent of yours may still be running (`o2ctl services list`, `read
   proc://`), or the pane can look idle while work is pending.
6. As the **last tool call of the turn**:
   `~/.agents/skills/create-revise-repeat/scripts/launch-compact.sh <prompt-file>`
7. End the turn with a short status. Do not call anything else; the driver waits for the pane to go idle.

The driver (`compact-and-continue.sh`) waits for idle, types `/compact`, waits until the session
transcript records a compaction, types the prompt, and checks the transcript recorded it. Log:
`~/.local/state/omp-compact/omp-compact-<time>.log`. Exit 3 = no compaction recorded (prompt sent
anyway), 4 = prompt never recorded.

## Preconditions and limits

- omp inside a **Tern** pane (`TERN_PANE` set). Input goes through the Tern daemon, so it works with the
  window unfocused or the screen locked. In another terminal there is no driver: tell the user to run
  `/compact` themselves and paste the prompt.
- The machine must stay awake.
- A "todo still open" reminder arriving after you end the turn: answer in text that you are stopping so
  compaction can run. Do not start more work.
- Test a changed driver on a throwaway session first: `tern new session crrtest --cwd /tmp/x
  --keep-open -- omp`, send it one message, then run the launcher with that pane's `TERN_PANE` and its
  `PI_SESSION_FILE`; afterwards `tern kill session crrtest`.

## After resuming

Read the handoff first, then verify its claims against the repository (`git log`, open PRs, checkouts)
before acting. State in the eval kernel may survive; files on disk and the handoff are authoritative.
