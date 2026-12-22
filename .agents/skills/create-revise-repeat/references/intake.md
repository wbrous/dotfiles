# Intake: settle everything before the user leaves

An unattended run stalls on any question, so ask once, early, with `ask`, and preselect the
recommendation (unanswered forms take it).

Intake records this run's choices within the global rules (`~/.omp/agent/APPEND_SYSTEM.md` on
git and checkouts, `~/Docs/git/push-signing.md` on signing); it does not override them.

| Question | Recommended default |
|---|---|
| Which work items, in what order, how far ("all Medium issues")? | a ranked list you show them |
| Which agent/model tier? Name a model only if the user does | the default `task` agent |
| May you push branches and open PRs? Merge them? Into which branch? | PRs yes; merge only into a non-production branch |
| Is a commit signature required? (a hardware-key touch blocks forever unattended) | sign normally; unsigned only if they choose it |
| What is off limits (production branch, deploys, data, spending)? | production is never touched |
| Compact and continue automatically? | yes, when work exceeds one context |

Check unattended blockers yourself: does a commit need a touch (`git config commit.gpgsign`, pinentry),
does a pre-push hook re-sign and abort, will the machine sleep (ask them to enable stay-awake), does any
tool prompt (credential helpers, `sudo`)? This machine's hooks: `~/Docs/git/push-signing.md`.

## Plan

- Read every item fully. Rank by dependency, then size. Items that build on each other ("do after X")
  go in different batches.
- About five independent items per batch. More agents means more merge conflicts, not more speed.
- Keep a `todo` list naming every item and every gate (review, UI, merge, audit).
- Read the repository first: package scripts, `AGENTS.md`, `.omp/skills/`, test helpers, how to start
  it locally. Put what agents need into their contract instead of letting each rediscover it.
- Prepare shared test data now: a seed script creating users and representative content with long names
  and edge cases. Everyone, agents included, uses the same one.
