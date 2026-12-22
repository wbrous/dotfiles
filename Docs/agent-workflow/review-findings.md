# Defects that passed tests

All of these were green when found. Use them as probes on the next project.

| Defect | Why tests missed it | Probe that finds it |
|---|---|---|
| Regex backtracking O(n^3) in a template parser run for every visitor | only tidy inputs | 2k/64k runs of spaces in an unterminated list |
| Search failing for terms over 48 bytes | local SQLite has no 50-byte `LIKE` limit | long search on the real runtime; make the test double enforce limits |
| Read-only tokens could create repos, issues, PRs, reactions | checked per route, not per method | every non-GET with a read token |
| Wrong bytes uploaded for an existing object destroyed it | happy-path upload only | corrupt upload over a good object |
| Parallel requests got past a password throttle; a PR closed mid-merge was merged anyway | sequential tests | concurrent requests; change state during the `await` |
| Upgrade re-enabled emails for users who had turned all off | fresh databases only | seed with the old release, open with the new code |
| `catch` blocks swallowing failures | nothing asserts on logs | grep the diff for `catch` |
| Module cache kept one user's private lookups after sign-out | one user per test | switch users in one page |
| Draft text saved under the next item's key after client navigation | component tests mount fresh | go #1 to #2 without reload |
| Two features reusing one global CSS class: 2 of 8 emojis visible | features reviewed separately | screenshot every state with all features present |
| One PR renamed a method, another's test mocked the old name | each branch green alone | run the suite after every merge |
