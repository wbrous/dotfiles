/*
 * Screenshot harness for the eval JavaScript kernel (needs its `tool` and `browser` globals).
 * Load once per kernel:
 *   eval(await Bun.file(`${process.env.HOME}/.agents/skills/create-revise-repeat/scripts/ui-harness.js`).text())
 *
 * crr.configure(options) then crr.capture(variant), crr.withServer(variant, fn), crr.go(), crr.shot().
 * Options:
 *   base      origin the pages are loaded from, e.g. "http://127.0.0.50:8750"
 *   routes    { name: path }
 *   outDir    where screenshots go: <outDir>/<variant>/<scheme>-<size>-<name>.png
 *   server    (variant) => shell command that serves `base` for that variant
 *   port, host  what to await before the server counts as ready
 *   viewports { size: {width, height} }  default desk 1280x900 and phone 390x844
 *   tab       relay tab name, default "crr"
 *   ready     CSS selector that stays present while a page is loading, e.g. ".skeleton"
 */
globalThis.crr = (() => {
  let cfg = null;
  const need = () => {
    if (!cfg) throw new Error("call crr.configure({...}) first");
    return cfg;
  };
  const configure = (options) => {
    for (const key of ["base", "routes", "outDir", "server", "port"]) if (options[key] === undefined) throw new Error(`configure: ${key} is required`);
    cfg = { host: "127.0.0.1", viewports: { desk: { width: 1280, height: 900 }, phone: { width: 390, height: 844 } }, tab: "crr", ready: null, ...options };
    return cfg;
  };
  const open = async () => {
    const c = need();
    return browser.open({ name: c.tab, url: "about:blank" });
  };
  /** Resolves once nothing listens on the server's address; throws if it stays busy for 10 s. */
  const released = () => tool.bash({
    i: "Waiting for the port",
    command: `for i in $(seq 50); do ss -ltnH | grep -q '${need().host}:${need().port} ' || exit 0; sleep 0.2; done; echo "${need().host}:${need().port} is still in use" >&2; exit 1`,
  });
  /** Runs `fn(tab)` while the variant's server is up, then stops the server whatever happened. */
  async function withServer(variant, fn) {
    const c = need();
    await released();
    const name = `crr-${variant}`;
    await tool.bash({ i: "Starting variant server", name, ready: { port: c.port, host: c.host, timeout: 90 }, command: c.server(variant) });
    try {
      return await fn(await open());
    } finally {
      await tool.bash({ i: "Stopping variant server", command: `o2ctl services stop ${name}` });
    }
  }
  /** Runs inside the tab's runtime (passed there as source): loads a page and waits for its content. */
  const navigate = async (page, a) => {
    // Variants share one origin: a cached response would show one variant the other's files.
    await page.setCacheEnabled(false);
    await page.emulateMediaFeatures([{ name: "prefers-color-scheme", value: a.scheme }]);
    await page.setViewport({ ...a.viewport, deviceScaleFactor: 1 });
    await page.goto("about:blank");
    await page.goto(a.url, { waitUntil: "networkidle0" });
    await page.waitForFunction((loading) => document.body.textContent.trim() && !(loading && document.querySelector(loading)), { timeout: 15000 }, a.ready);
    await new Promise((r) => setTimeout(r, 250));
  };
  const target = (size, path, scheme) => {
    const c = need();
    return { scheme, viewport: c.viewports[size], url: c.base + path, ready: c.ready };
  };
  /** Loads `path` at viewport `size` and waits until it has text and no loading placeholder. */
  async function go(tab, size, path, scheme = "dark") {
    await tab.run(async ({ page }, source, a) => { await eval(source)(page, a); }, { args: [navigate.toString(), target(size, path, scheme)], timeout: 60 });
  }
  /** Saves a full-page screenshot of the tab to `file`. */
  async function shot(tab, file) {
    const taken = await tab.screenshot({ fullPage: true, format: "png", silent: true });
    await Bun.$`mkdir -p ${file.slice(0, file.lastIndexOf("/"))} && cp ${taken} ${file}`.quiet();
  }
  /**
   * Screenshots every route at every viewport for one variant.
   * @returns problems found: console errors, page errors, horizontal overflow, pages that never loaded.
   */
  async function capture(variant, { names = null, scheme = "dark", now = null } = {}) {
    const c = need();
    const pages = Object.keys(c.viewports).flatMap((size) => (names ?? Object.keys(c.routes)).map((name) => ({
      label: `${name}@${size}`, file: `${c.outDir}/${variant}/${scheme}-${size}-${name}.png`, at: target(size, c.routes[name], scheme),
    })));
    await Bun.$`mkdir -p ${`${c.outDir}/${variant}`}`.quiet();
    // One tab.run for the whole sweep: listeners do not outlive the run that added them.
    return withServer(variant, (tab) => tab.run(async ({ page, tab: t }, source, list, clock) => {
      const load = eval(source);
      const fs = await import("node:fs/promises");
      const report = [];
      const errors = [];
      const onConsole = (m) => m.type() === "error" && errors.push(m.text());
      const onError = (e) => errors.push(String(e));
      page.on("console", onConsole);
      page.on("pageerror", onError);
      // A fixed clock keeps "3 minutes ago" from differing between variants.
      const frozen = clock === null ? null : await page.evaluateOnNewDocument((time) => { Date.now = () => time; }, clock);
      try {
        for (const { label, file, at } of list) {
          errors.length = 0;
          try {
            await load(page, at);
          } catch (e) {
            report.push(`${label}: did not load: ${String(e).slice(0, 200)}`);
            continue;
          }
          await fs.copyFile(await t.screenshot({ fullPage: true, format: "png", silent: true }), file);
          const over = await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
          if (over > 0) report.push(`${label}: horizontal overflow ${over}px`);
          if (errors.length) report.push(`${label}: ${errors.join(" | ").slice(0, 300)}`);
        }
      } finally {
        page.off("console", onConsole);
        page.off("pageerror", onError);
        if (frozen) await page.removeScriptToEvaluateOnNewDocument(frozen.identifier);
      }
      return report;
    }, { args: [navigate.toString(), pages, now], timeout: 600 }));
  }
  return { configure, withServer, go, shot, capture };
})();
