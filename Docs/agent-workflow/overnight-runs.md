# Overnight runs

Reference run (2026-12-21/22, a Cloudflare Workers git host): 7 small and 16 medium issues plus a final
audit, about 27 PRs, one compaction, ending at 1112 passing tests.

## An unattended run stalls on the first prompt
- **Symptom:** hours lost waiting for a fingerprint touch, a form answer or a sleeping machine.
- **Fix:** before the user leaves, settle signing, merge authority, off-limits targets and continuation,
  and have them enable stay-awake. Give every form a preselected recommendation.
- Signing choice used: unsigned commits on feature branches, GitHub-signed squash merges into `dev`,
  production untouched. This was authorized for that run only.

## Work does not fit one context
- **Fix:** finish a batch completely (merged, checked, cleaned), write a handoff, then have a detached
  driver type `/compact` and a one-line resume prompt. See the skill's `references/continuity.md`.
- The handoff is what survived, not the summary: quote the user's words, record the agent contract, ports,
  seed script, merge commands and the known traps.
- `/tmp` artifacts (seed scripts, helpers) vanish on reboot. Anything a later batch needs goes in the
  skill, the repository or `~/.local/state/`.

## Batch size
Five independent items per batch worked. Items that depend on each other went in later batches. The last
item (a protocol layer over an earlier one) ran alone.

## The final audit is not optional
Twenty-three reviewed and tested features still had, combined: read-only tokens that could write, a
query limit that only production enforces, an upload path that destroyed existing data, an upgrade that
re-enabled email for people who had turned it off, and phone layouts that scrolled sideways. Fresh agents
with disjoint missions (server, end-to-end, UI) found them.

## Reporting
Verdict and required user actions first: an open `dev -> prod` PR ships everything at once; the hosting
provider's production-branch setting must follow a branch rename.
