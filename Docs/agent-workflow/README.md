# Agent workflow

How to ship many changes with omp subagents without letting bad code through: what goes wrong and why
the process looks the way it does. The procedure and scripts are the global skill
`~/.agents/skills/create-revise-repeat/` (`skill://create-revise-repeat`); these files hold the evidence
behind it. Change the procedure there and record the reason here.

- [overnight-runs.md](overnight-runs.md) - preparing an unattended run, batching, handoff, compaction, reporting
- [subagents.md](subagents.md) - how agents fail, what the contract must say, review and send-back
- [review-findings.md](review-findings.md) - real defects that passed tests, and the probe that caught each
- [ui-review.md](ui-review.md) - baseline-against-branch screenshot review and its false results
- [merging.md](merging.md) - integrating many parallel PRs, squash merges, renaming branches under open PRs

- [clarifications.md](clarifications.md) - dated user corrections on working with the user; read before live testing together

Related: [omp/sessions-and-config.md](../omp/sessions-and-config.md) (self-compaction),
[git/push-signing.md](../git/push-signing.md) (signing that blocks unattended commits),
[web-stack/cloudflare-workers.md](../web-stack/cloudflare-workers.md) (platform limits, local servers).
