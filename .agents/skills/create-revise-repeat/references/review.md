# Code review checklist

Read the whole diff of each PR (`git diff origin/<base>...origin/<branch> -- src`), server first.
Compare it with the plan line by line; an unmentioned step is a missing step.

## What has slipped past agents before

| Class | Look for | Proof |
|---|---|---|
| Catastrophic regex | overlapping quantifiers (`\s*([^x]*)\s*`), `(.*)$` after `\s+`, unanchored greedy | time it on 2k and 64k adversarial input |
| Platform limits the test double does not enforce | SQL compound selects, bound parameters, `LIKE` length, row size, CPU/memory caps | read the platform docs; make the double enforce them |
| Read-only credential can write | permission checked per route instead of once for every non-read method | call each write with a read token |
| Silent failure | empty or `.catch(() => {})`, a default returned on error | grep `catch` in the diff |
| Cross-user or cross-item leakage | module-level caches, drafts or component state keyed without user/subject | sign out and in; navigate #1 to #2 |
| Race across `await` | check, await, write; throttles and quotas checked before hashing | send requests in parallel |
| Data destroyed by bad input | overwrite then verify; delete on mismatch of an existing object | upload wrong bytes over a good object |
| Unbounded work | per-item fan-out, N+1, self-repeating recursive structures, huge lists | feed the maximum |
| Unescaped paths and names | `%2F`, `..`, malformed `%`, non-ASCII filenames in headers | expect 4xx, never 500 |
| Orphaned storage | deleting the parent; an upload finishing during deletion | list the store after deleting |
| Upgrade path | new columns or categories defaulting wrongly for old data | build the old schema, open with new code |

## Cross-PR hazards (review the combination)

- Two PRs add the same kind of thing (timeline id families, list filter fields, union members): after
  the merge each must still be distinct and handled everywhere.
- A function renamed by one PR and mocked by another's test: each passes, together they fail.
- A helper or constant invented twice: keep one.

## Verdict

Pass, or send back with the probe. A cosmetic leftover is one line in the report, not a round.
