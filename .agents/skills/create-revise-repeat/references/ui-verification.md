# UI verification: baseline against branch

Goal: every pixel that changed changed on purpose, and every new pixel matches the site.

## Recipe

1. Checkouts per the global checkout rules: `ui-main` (base) and `ui-<item>` (branch); build all of them.
2. Seed **once** with the base build into one state directory, with long names and titles, wide content
   and every object state. If a branch changes what seeding needs, fix the seed script.
3. Sign in **in the browser** against the seeded server so the session is stored in that state, stop it,
   copy the state directory per variant. Identical data, identical login.
4. Load the harness and capture every route at 1280 and 390 wide with one fixed `now`:

   ```js
   eval(await Bun.file(`${process.env.HOME}/.agents/skills/create-revise-repeat/scripts/ui-harness.js`).text());
   crr.configure({ base: "http://127.0.0.50:8750", port: 8750, host: "127.0.0.50", outDir: "/tmp/ui/shots",
     routes: { repo: "/alice/demo" }, ready: ".skeleton",
     server: (v) => `cd <checkout of v> && <dev server on base, state dir /tmp/ui/state-${v}>` });
   const now = Date.now();
   for (const v of ["main", "item"]) print(v, await crr.capture(v, { now }));
   ```
5. `scripts/pixel-diff.sh /tmp/ui/shots/main /tmp/ui/shots/item /tmp/ui/sheets`.
6. Explain every line: expected (the feature) or a defect. Then **look** at the sheets and new pages; a
   pixel count says nothing about a new page. Montage several into one image
   (`magick montage -tile 4x -geometry '700x1100>+8+8' *.png sheet.png`).
7. Capture interactive states (`crr.withServer` + `crr.go` + tab clicks + `crr.shot`): menus, pickers,
   dialogs, filled forms, errors, empty, uploading; create their data through the API first. Check light
   theme, a user without permission, and anonymous.
8. Fix in the owning branch, rebuild, re-shoot, and confirm the screenshot is newer than the build.

## Defects that recur

Native file inputs and selects that do not match the site; a status icon or long label wrapping onto its
own line; header actions dropping below a long title on phones; a global class reused by an unrelated
component (styles leak); grid/flex children without `min-width: 0` causing sideways scroll; a tab bar
that no longer fits once two branches each add a tab; missing page titles; layout that only breaks when
two features are present together, so capture the merged result too.

## Harness notes

- Variants share one origin, so the harness disables the browser cache; with it, both variants can
  screenshot the same cached files and "match".
- Console listeners live only inside the `tab.run` that added them.
- Over the relay use `tab.screenshot`; `page.screenshot` times out.
- Stop the previous server and wait for the port before starting the next one.
- `tab.waitForSelector` fails fast; poll with `waitForFunction` or sleep before acting after `go`.
