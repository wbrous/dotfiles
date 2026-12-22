# Subagents

## "All plan steps done" is a claim
- **Symptom:** agents report success with a defect in the diff.
- **Fix:** read every diff and probe it. Of the first seven PRs, four needed a second round (swallowed
  errors, user-independent cache, drafts leaking between threads, duplicated validation rules).
- Read the "not checked" and "left open" parts of each report; those become your work.

## Diff review alone misses removed features
A PR replaced a toolbar and silently dropped its "Raw" download button. The diff review passed it; the
screenshot comparison caught it.

## Agents start their own browser
- **Cause:** subagents do not use the browser relay by default.
- **Fix:** the contract says `browser.open` with `app: "relay"`, a unique tab name, and close it.

## Agents collide on servers
Give each its own IP (`127.0.0.N`), port, inspector port and state directory; tell it to stop the server
and delete the state.

## Agents write into the user's folder
- **Symptom:** an auditor's first edits landed in the project folder instead of its checkout.
- **Fix:** it moved and reverted them; after every batch run `git status` in the user's folder.

## A hard merge belongs to the author
A PR conflicting with four other features was sent back to the agent that wrote it, with a numbered list
of behaviour that had to survive. Parked agents revive on a message and keep their context.

## Probe messages beat opinions
Send the input, the measurement and the expected behaviour (for example: "2,000 spaces take 1.3 s; a
64 KiB template hangs the object; make it linear and test the worst cases with a time bound"). The agent
then fixed the two sibling patterns as well.

## Model choice
Use the default agent unless the user names a model. Asked-for models are a per-run choice, not a
standing preference.
