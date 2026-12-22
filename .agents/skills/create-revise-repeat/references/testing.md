# Testing

## What a test is for

Above every test: `// If this fails: <the bug it has found>`. No answer, delete it. Test contracts with
real inputs and outputs; mock only when nothing else works; one property per test; restore env, clock
and filesystem. Cover boundaries (zero, negative, empty, whitespace, max, max+1), round-trips of every
encode/decode pair, and closed sets exhaustively so adding a member breaks the test.

## Layers, cheapest first

1. Pure functions, validators, parsers: most bugs, fastest. Add timing bounds for anything that parses
   user input.
2. Modules against an **in-memory double that enforces the real platform's limits**. A lenient double
   is how a query that fails in production passes every test.
3. The running server with real clients (`git`, `git-lfs`, `npm`, `curl`): end-to-end scripts. Run them
   again after the last server change, not only when written.
4. Upgrade: create data with the released version (run it, seed, stop), then run the new code on the
   same state; or build the old schema from the released commit inside a test.
5. Lifecycle: rename, fork, transfer and delete an object that used every feature; assert nothing is
   left in storage and quotas are freed.

## When to run what

- While editing: nothing. When done: typecheck plus the tests of the changed code and its callers.
- At each merge and at the end: the whole suite and build, then end-to-end.
- A missing tool (`git-lfs`) is fetched into a temp dir and removed afterwards, not skipped.
