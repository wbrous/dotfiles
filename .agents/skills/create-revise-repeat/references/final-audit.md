# Final audit

After the last merge, spawn fresh agents (they have not convinced themselves the code is fine) with
disjoint missions, each fixing what it finds in its own PR against the base. Tell them: verified
findings only, no rewrites for taste, fix pre-existing defects too.

| Auditor | Mission |
|---|---|
| Server/security | platform limits the tests miss; permission matrix for every new endpoint and token scope; unbounded memory/CPU; regex; races; quotas; orphaned storage; upgrade from the released version; the leftovers you list |
| End-to-end | all end-to-end scripts; upgrade on real old state; rename/fork/delete lifecycle; every guard through every client |
| UI | every route and interactive state with **all** features populated at once, both widths and themes, no-permission and anonymous users; titles, focus, back/forward, console |

Then you: review each audit diff like any PR, merge in turn, re-run the end-to-end scripts on the final
tree, fix what auditors "saw but did not change" (those are yours), check the user's folder is clean,
remove checkouts, servers and state, and confirm CI on the final commit.

## Report

Lead with the verdict and anything the user must do before shipping (an open production PR, a setting to
change). Then what landed (a table), the defects that mattered, known limits, and side effects you caused
(browser permissions, unsigned commits, files touched by mistake). No narration.
