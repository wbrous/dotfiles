---
name: create-revise-repeat
description: Use when asked to build several features or issues with subagents, run a long or overnight development loop, review and merge many agent PRs, do a rigorous UI/pixel review or final quality pass, or compact the session and keep working ("continue until done").
---

# Create, revise, repeat

A loop for shipping many changes with subagents without letting bad code through: plan, delegate,
review, verify on the running product, merge one at a time, audit, hand off, repeat.
You own the result. A subagent's "done" is a claim until you have checked it.

Global rules in `~/.omp/agent/APPEND_SYSTEM.md` apply unchanged: checkouts, git and push authority,
branch prefix, browser relay, code and test rules. This skill does not restate them; it adds only
the loop below. If this skill and the global rules disagree, the global rules win.

## The loop

```
intake -> pick a batch -> delegate -> review code -> verify UI -> integrate -> batch check
   ^                                                                              |
   +------ compact and continue (handoff) <------ more work left? <---------------+
                                                        |  no
                                                  final audit -> report
```

| Step | Do | Read |
|---|---|---|
| 0 Intake | Settle scope, authority and delivery while the user is present | [intake](references/intake.md) |
| 1 Delegate | One agent per work item, own checkout, own PR, a numbered plan | [delegation](references/delegation.md) |
| 2 Review | Read every diff; send back once, then fix it yourself | [review](references/review.md) |
| 3 Test | Tests that find real bugs; real clients; upgrade paths | [testing](references/testing.md) |
| 4 UI | Same seeded data, baseline against branch, pixel diff, then look | [ui-verification](references/ui-verification.md) |
| 5 Integrate | Merge PRs one at a time; re-verify after every conflict | [integration](references/integration.md) |
| 6 Audit | Fresh agents attack the combined result | [final-audit](references/final-audit.md) |
| 7 Continue | Handoff file, detached `/compact`, one-line resume prompt | [continuity](references/continuity.md) |

## Loop rules

1. **Verify claims at the source.** Read the diff, run the check, look at the screenshot. Note what the
   agent says it did *not* check, and check it yourself.
2. **Fix what you find**, whoever wrote it, in the most relevant PR.
3. **Never put a command and something that depends on it in the same parallel tool block.** A
   screenshot taken while the build still runs, or a harness reloaded while it is being edited, gives
   confident wrong results.
4. **Ask nothing while the user is away.** Choose the conservative option, record it, report it.
5. **Finish or say what is missing** in the report.

## Scripts

In `scripts/`; each states its contract in its header.

| Script | Purpose |
|---|---|
| `launch-compact.sh PROMPT_FILE` | compact this omp session and resume it (last action of a turn) |
| `integrate.sh` (source it) | `start BRANCH`, `check`, `finish PR` in an integration checkout |
| `resolve-conflicts.py FILE CHOICE...` | resolve each hunk explicitly |
| `pixel-diff.sh BASE_DIR NEW_DIR [OUT_DIR]` | what changed between two screenshot sets |
| `ui-harness.js` | eval-kernel helpers: serve a variant, screenshot every route, report console errors and overflow |

Template: [templates/handoff.md](templates/handoff.md).

Rationale and incident history: `~/Docs/agent-workflow/README.md`.
