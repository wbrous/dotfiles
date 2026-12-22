# Integrating parallel PRs

Every PR was green alone. The combination is new code nobody has run.

```sh
cd <repo> && git fetch -q; open the integration checkout per the global checkout rules (name `integrate`, rev `origin/<base>`)
cd <printed path>
export BASE=<base> CHECK='<typecheck> && <tests> && <build>'   # UNSIGNED=1 only if the user chose it
. ~/.agents/skills/create-revise-repeat/scripts/integrate.sh
start <branch>      # merges the base, prints conflict hunks
~/.agents/skills/create-revise-repeat/scripts/resolve-conflicts.py <file> both theirs @/tmp/hunk3
check               # refuses leftover markers, runs CHECK
finish <pr>         # commit, push, squash-merge, wait until the base contains it
```

`finish` stages tracked files; `git add` a new file you created while resolving.

Order: foundations first (what others import), then by size; the branch likeliest to conflict with
everything goes last.

## Resolving

- `both` suits additive lists only when neither side's last entry relied on a shared closing line. Read
  the result: a lost `}` or comma is the usual damage.
- JSON arrays (tsconfig `include`) and import lists need a union, not concatenation.
- When two features touch one form, write the combined logic deliberately, then test that screen in the
  browser.
- Twenty-plus conflicted files between two similar features: give it to the author agent with a numbered
  list of invariants.
- `git rerere` replays earlier resolutions; read the replayed files anyway.
- A squash merge can lag: never start the next branch before the fetched base contains the last one.
