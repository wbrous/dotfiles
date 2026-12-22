# git clarifications

## 2026-12-17 New branch work goes in an ovnfs checkout
**Said:** "move this to an ovnfs workspace … diff folder, agent running here already … move current folder back to dev".
**Wrong:** Ran `git switch -c` and installed deps directly in the user's project folder while another agent was working there.
**Rule:** When asked for a new branch/feature, open an `ovnfs new --name <x>` checkout and do all branch switching and edits there; never change the branch or files of the user's folder, which another agent may be using.
**Scope:** All repos, any multi-step branch work.

## 2026-12-21 All project changes go through ovnfs
**Said:** "I want you to use ovnfs from now on. make APPEND SYSTEM require this".
**Wrong:** Required checkouts only for new branch/feature work (2026-12-17 entry).
**Rule:** Make every project change in an ovnfs checkout and deliver it with `land`/`apply`; steps and exceptions are in APPEND_SYSTEM.md "Checkouts".
**Scope:** All repos, any size of change; not live `$HOME` dotfiles or `~/Docs`.
