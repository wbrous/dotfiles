# shellcheck shell=bash
# integrate.sh - source in bash, inside a dedicated integration checkout, to land PRs one at a time.
#
# Settings (export before sourcing or calling):
#   BASE      branch PRs merge into (default: dev)
#   CHECK     command that proves the tree is sound, e.g. "npm run typecheck && npx vitest run && npm run build" (required)
#   UNSIGNED  "1" to commit unsigned and skip a re-signing pre-push hook. Only with the user's consent.
#
# start BRANCH   check out the PR branch and merge BASE into it; prints conflict hunks. 0 even with conflicts.
# check          fails on leftover conflict markers or a failing CHECK.
# finish PR      check, commit the merge, push, squash-merge PR, and wait until origin/BASE contains it.

: "${BASE:=dev}"

start() {
  [[ $# -eq 1 ]] || { echo "usage: start BRANCH" >&2; return 2; }
  [[ -z $(git status --porcelain --untracked-files=no) ]] || { echo "the checkout has uncommitted changes" >&2; return 1; }
  git fetch -q origin && git switch -q -C "$1" "origin/$1" || return 1
  if ! git merge -q --no-commit --no-ff "origin/$BASE"; then
    local f
    git diff --name-only --diff-filter=U | while IFS= read -r f; do
      echo "=== $f"
      awk '/^<<<<<<< /{p=1} p{print NR": "$0} /^>>>>>>> /{p=0}' "$f"
    done
  fi
}

check() {
  : "${CHECK:?set CHECK to the command that proves the tree is sound}"
  if git grep -nE '^(<<<<<<<|>>>>>>>|\|\|\|\|\|\|\|)( |$)'; then echo "CONFLICT MARKERS LEFT" >&2; return 1; fi
  local log
  log=$(mktemp) || return 1
  if ! bash -c "$CHECK" >"$log" 2>&1; then
    tail -60 "$log" >&2
    echo "check FAILED (full log: $log)" >&2
    return 1
  fi
  rm -f "$log"
  echo "check ok"
}

finish() {
  [[ $# -eq 1 ]] || { echo "usage: finish PR_NUMBER" >&2; return 2; }
  check || return 1
  git add -u || return 1
  local -a commit=(git commit -q -m "Merge $BASE") push=(command git push -q origin HEAD)
  if [[ ${UNSIGNED:-} == 1 ]]; then
    commit=(git -c commit.gpgsign=false commit -q -m "Merge $BASE")
    push=(env GIT_PRE_PUSH_RESIGNED=1 git push -q origin HEAD)
  fi
  # Nothing to commit when the branch already contained BASE.
  if git rev-parse -q --verify MERGE_HEAD >/dev/null; then "${commit[@]}" || return 1; fi
  "${push[@]}" || return 1
  local state=""
  for _ in $(seq 30); do
    state=$(gh pr view "$1" --json mergeable -q .mergeable) || return 1
    [[ $state == MERGEABLE ]] && break
    sleep 2
  done
  [[ $state == MERGEABLE ]] || { echo "PR $1 is $state, not mergeable" >&2; return 1; }
  gh pr merge "$1" --squash || return 1
  # The next start must see this merge: wait until the fetched base carries it.
  local oid
  oid=$(gh pr view "$1" --json mergeCommit -q .mergeCommit.oid) || return 1
  for _ in $(seq 30); do
    git fetch -q origin && git merge-base --is-ancestor "$oid" "origin/$BASE" 2>/dev/null && { echo "merged $1 as $oid"; return 0; }
    sleep 2
  done
  echo "PR $1 merged, but origin/$BASE does not contain $oid yet" >&2
  return 1
}
