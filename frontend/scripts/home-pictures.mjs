// Pictures of Home in all its moments (docs/specs/home.md), with invented people, for review.
//   node frontend/scripts/home-pictures.mjs --out <folder> [--base http://127.0.0.1:5187] [--only morning,visitor]
// Needs a dev server with the Home WASM (scripts/build-home.sh). Run in E2B; never commit the pictures.
import { chromium } from "@playwright/test";
import { mkdir, readFile } from "node:fs/promises";
import path from "node:path";

const args = process.argv.slice(2);
const option = (name, fallback) => (args.includes(`--${name}`) ? args[args.indexOf(`--${name}`) + 1] : fallback);
const base = option("base", "http://127.0.0.1:5187");
const out = path.resolve(option("out", "test-results/home-pictures"));
const source = await readFile(new URL("../src/lib/home/scenes.ts", import.meta.url), "utf8");
const scenes = Object.fromEntries([...source.slice(source.indexOf("SCENES = {"), source.indexOf("} as const")).matchAll(/"?([a-z-]+)"?: "(2026[^"]+)"/g)].map(([, name, time]) => [name, time]));
const only = option("only", Object.keys(scenes).join(",")).split(",");
const devices = {
  iphone: { viewport: { width: 390, height: 844 }, deviceScaleFactor: 2, isMobile: true, hasTouch: true },
  ipad: { viewport: { width: 834, height: 1194 }, deviceScaleFactor: 1.5, isMobile: true, hasTouch: true },
  laptop: { viewport: { width: 1440, height: 900 }, deviceScaleFactor: 1 },
};
await mkdir(out, { recursive: true });
const browser = await chromium.launch();
let failed = false;
for (const [device, size] of Object.entries(devices)) {
  for (const name of only) {
    const context = await browser.newContext({ ...size, colorScheme: option("theme", "dark"), timezoneId: "Europe/Berlin", locale: option("locale", "en-GB"), reducedMotion: "reduce" });
    const page = await context.newPage();
    page.on("pageerror", (error) => { failed = true; console.error(`${device} ${name}: ${error.message}`); });
    await page.clock.setFixedTime(new Date(`${scenes[name]}+01:00`));
    await page.goto(`${base}/?home=on&design=refined&scene=${name}`);
    await page.locator(".home-page .home-section").first().waitFor({ timeout: 30_000 });
    await page.waitForTimeout(600);
    const shot = async (suffix = "") => {
      await page.screenshot({ path: path.join(out, `${name}${suffix}-${device}-top.png`) });
      // The whole page without the bars, which would stand in its middle.
      await page.addStyleTag({ content: ".nav-position,.add-fab,.view-pill,.view-fab,.filter-fab,.options-fab,.app-shell::after{visibility:hidden!important}" }).then(async (style) => {
        await page.screenshot({ path: path.join(out, `${name}${suffix}-${device}.png`), fullPage: true });
        await style.evaluate((node) => node.remove());
      });
    };
    await shot();
    if (name === "visitor") {
      await page.locator('[data-tile="games"]').click();
      await page.locator('[data-tile="crafts"]').click();
      await page.locator('[data-topic="sewing"]').click();
      await page.locator(".home-picker").screenshot({ path: path.join(out, `visitor-picked-${device}.png`) });
      await page.locator(".home-apply").click();
      await page.locator(".home-greeting").waitFor();
      await page.waitForTimeout(600);
      await shot("-filtered");
      await page.locator(".filter-fab").click();
      await page.waitForTimeout(500);
      await page.screenshot({ path: path.join(out, `visitor-filter-menu-${device}.png`) });
    }
    await context.close();
  }
}
await browser.close();
console.log(failed ? "page errors above" : `pictures in ${out}`);
process.exit(failed ? 1 : 0);
