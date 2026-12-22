# Merging many parallel PRs

Procedure and helpers: the skill's `references/integration.md`, `scripts/integrate.sh`,
`scripts/resolve-conflicts.py`.

## Each PR merges cleanly into the base but not with the others
`mergeable` on GitHub speaks only of the current base. After each merge, merge the new base into the next
branch in an integration checkout, run the full check, push, then squash-merge.

## Concatenating both sides breaks syntax
Lists whose sides share a closing line lose a bracket or comma; JSON `include` arrays need a union. Read
the resolved file and let `check` run.

## The next branch starts from a base without the last merge
The squash lands on the remote a moment later. Fetch until the base contains the merge commit
(`git merge-base --is-ancestor`) before continuing; `finish` does this.

## A renamed function breaks another branch's test
Git reports no conflict. Only running the suite on the combination shows it.

## Renaming the default branch under open PRs (GitHub)
```sh
gh api -X POST repos/<owner>/<repo>/branches/main/rename -f new_name=prod
git fetch --prune
gh api -X POST repos/<owner>/<repo>/git/refs -f ref=refs/heads/dev -f sha=$(git rev-parse origin/prod)
gh repo edit <owner>/<repo> --default-branch dev
gh pr edit <n> --base dev   # each open PR
```
Then tell the user to point the host's production branch (e.g. Cloudflare Workers Builds) at `prod`, and
update any repository note that names `main`.

## Committing without a fingerprint, when the user chose it
`git -c commit.gpgsign=false commit`, then `GIT_PRE_PUSH_RESIGNED=1 command git push`, which skips only the
re-signing pre-push hook on this machine. Never change git config. Needs explicit authorization in that
conversation. See [git/push-signing.md](../git/push-signing.md).
