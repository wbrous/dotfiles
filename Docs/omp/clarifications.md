# omp clarifications

Dated user corrections for omp topics only. Cite when a request contradicts one. Newest last.

## 2026-11-29 Supersede only after asking
**Said**: Superseding a clarification entry happens ONLY after asking the user about the contradiction.
**Wrong**: Rule text implied I could mark entries superseded once the user seemed to confirm.
**Rule**: On contradiction, cite the entry, stop, ask; supersede only after explicit confirmation.
**Scope**: all areas (see APPEND_SYSTEM.md "Corrections and Clarifications").

## 2026-12-21 Browser work uses the Chrome extension
**Said**: Agents always use the Chrome extension, not their own headless browser; if Chromium isn't open, open the normal one and move it to the Hyprland scratchpad.
**Wrong**: Nothing stopped agents from launching their own browser.
**Rule**: Browser work goes through the relay in the normal Chromium, parked on `special:scratchpad` when the agent opened it.
**Scope**: all agents (see APPEND_SYSTEM.md "Browser").

## 2026-12-21 Compaction needs an external driver, tested first
**Said:** "when you run /compact you will not be able to do anything after that, so you need to launch an external script to do it. maybe test that rq on a separate window to make sure it works first try"
**Wrong:** planned to type /compact with computer use from inside the session.
**Rule:** drive self-compaction from a detached script, tested on a throwaway session before relying on it.
**Scope:** any request to compact and continue. How: sessions-and-config.md.
