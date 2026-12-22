# Delegation

One `task` call per batch. `context` holds the contract shared by all agents; each `task` holds only
its target and numbered plan. Agents start blank: what you do not write, they do not know.

## Shared contract (fill in the <...>)

```
# Goal
Each task implements one work item of <repo> as its own PR against `<base>` (<base> = <oid>).
The user is <away/present> and demands <their words>.

# Workflow (contract)
1. Read your item. Implement <required sections> only, not <optional sections>. Follow the numbered
   plan; if a step is wrong, say why and do the right thing, never silently drop it.
2. `cd <repo> && git fetch -q && ovnfs new --name <item> --rev origin/<base>`; work only there.
3. Branch `<prefix>/<item>-slug`. One commit: <signed | `git -c commit.gpgsign=false commit`>.
   Push: <command>. Never push to <protected branches>. Never change git config.
4. `gh pr create --base <base>` with "Closes #N". Do NOT merge.
5. From <repo>: `ovnfs apply <item> --branch <branch>`, then `ovnfs rm <item>`.
6. Report: PR URL, commit, each plan step done/not done, every check with its result, what you did
   NOT check, anything left open.

# Code rules
Reuse existing patterns. Doc comments state contracts. No empty catch, `any`, ignore-comments, weakened
tests or stubs. Every test has a comment naming the bug it catches. Everything user-supplied is bounded
in size and count; permission is checked server-side; private data reveals nothing; no pattern that can
backtrack super-linearly. Keep hunks small: other PRs touch <shared files>.

# Checks (after your last edit)
<exact commands>

# UI verification
Unchanged pages must not move by a pixel. New controls match existing height, radius, font, spacing.
Check 1280px and 390px, dark and light, no horizontal overflow, no console errors, long names wrap.
Browser only via `browser.open` with `app: "relay"`; own tab name; close it. Server: named service
<command with this item's own ip/port/state dir>; seed with <command>. Stop it and delete state after.
```

Say `app: "relay"` explicitly: subagents otherwise start their own browser. Give each agent its own
address, ports and state directory, or they kill each other's servers.

## A good per-item plan

Numbered, concrete, and it names the failure you fear:

- data model and **migration from the old schema**, with a test that upgrades real old data;
- who may do each action; missing and forbidden look identical where existence is secret;
- limits (size, count, history) and what happens at them;
- concurrency (two requests at once; state changing across an `await`);
- **every** code path that performs the guarded action (agent lists them in its report);
- UI states: empty, error, loading, no permission, narrow screen;
- proof with a real client (`git`, `npm`, `curl`), not only unit tests.

Set `solutionSpace` to say what is still open.

## While they run

- Review finished PRs as they arrive; do not wait for the batch.
- Send a defect back with the probe that shows it (input, measurement, expected behaviour) and the class
  to audit, not just the instance. Second failure: fix it yourself.
- Hand a hard merge back to the agent that wrote the feature, with a numbered list of what must survive.
  It still has the context.
- `wait` when blocked; never poll. Idle agents keep their context and can be messaged again.
