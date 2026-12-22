# UI review by screenshot comparison

Method and harness: the skill's `references/ui-verification.md`, `scripts/ui-harness.js`,
`scripts/pixel-diff.sh`. These are the ways it gave wrong answers.

## Every shot is the signed-out page
- **Cause:** the variant's state directory had no session; `401` console errors on admin pages.
- **Fix:** sign in in the browser against the seeded server, then copy that state per variant.

## Base and branch match although they differ
- **Cause:** all variants share one origin, so cached assets from the first are reused.
- **Fix:** `page.setCacheEnabled(false)` (the harness does it).

## Console errors are missing
Listeners attached in one `tab.run` are gone in the next. Attach and collect within one call.

## A fix "did not work"
- **Cause:** the screenshot ran in parallel with the build, or the built asset was stale.
- **Fix:** run build, then shoot, as separate steps; compare file times.

## `Page.captureScreenshot` times out over the relay
Use `tab.screenshot`, not `page.screenshot`.

## `Port already accepts connections`
A dev server outlived its service. `ss -ltnp | grep <port>`, then `pkill -f 'ip 127.0.0.50'`, and wait
until the port is free before starting the next variant.

## Timestamps make every page differ
Freeze `Date.now` to one value for all variants with `evaluateOnNewDocument`.

## A zero or tiny pixel count is not approval
New pages have no baseline, and expected differences can still look wrong. Montage and look, including
hover-free interactive states, both widths, both themes.
