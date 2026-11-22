// Web reference for the native Apple app: screenshots plus computed geometry/styles of the
// rendered web UI at the same sizes the iOS UI tests use. The Apple CI workflow compares the
// simulator screenshots with these (apple/scripts/compare-screenshots.mjs).
//
//   node frontend/scripts/apple-reference.mjs [--base http://127.0.0.1:5187/] [--out dir] [--only people,chats]
//
// Needs a running web app (pnpm --dir frontend dev, or the deployed demo with --base). Uses a
// fixed per-visit seed (crypto.randomUUID) so people appear in the same order as in the native
// UI tests (launch argument -SHSeed apple-reference), reduced motion, and the light palette.
import { chromium } from "@playwright/test";
import { mkdir, writeFile } from "node:fs/promises";
import path from "node:path";

const args = process.argv.slice(2);
const option = (name, fallback) => {
  const index = args.indexOf(`--${name}`);
  return index >= 0 ? args[index + 1] : fallback;
};
const base = option("base", "http://127.0.0.1:5187/");
const out = path.resolve(option("out", "test-results/apple-reference"));
const only = option("only", "")?.split(",").filter(Boolean);
export const SEED = "apple-reference";

// Same names/sizes as apple/SocialHubUITests (iPhone 17 and iPad Air 11-inch in points).
export const DEVICES = {
  iphone: { width: 402, height: 874, scale: 3 },
  ipad: { width: 820, height: 1180, scale: 2 },
};

// Each state: how to reach it from a fresh load, and which elements to measure.
const shell = [".header-left .more-toggle", ".header-right .share", ".header-right .my-profile", ".bottom-nav", ".bottom-nav a[aria-current=page]", ".bottom-nav a span", ".add-fab", ".filter-fab", ".view-fab"];
const heading = [".group-heading", ".group-kicker", ".group-title"];
export const STATES = [
  { id: "people", hash: "people", measure: [...shell, ...heading, ".people-grid", ".profile-card", ".profile-card .identity strong"] },
  { id: "posts", hash: "posts", measure: [...shell, ...heading, ".post-card", ".post-card .author img", ".post-card .author strong", ".post-card small", ".post-card .post-text", ".post-card .post-location", ".post-card footer", ".post-media"] },
  { id: "events", hash: "events", measure: [...shell, ...heading, ".map-wrap", ".community-pin-label", ".community-cluster", ".gathering", ".gathering .thumbnail", ".gathering .content strong, .gathering .content h3"] },
  { id: "spaces", hash: "spaces", measure: [...shell, ...heading, ".map-wrap", ".gathering", ".gathering .thumbnail"] },
  { id: "chats", hash: "chats", measure: [...shell, ".list-heading", ".older-heading", ".chat-item", ".chat-item .portrait", ".chat-item strong", ".chat-item time", ".chat-item .excerpt", ".chat-item .unread"] },
  { id: "chat-open", hash: "chats", click: ".chat-item", measure: [".conversation header, .conversation .chat-header", ".conversation [class*=breadcrumb], .conversation .back-chat", ".message-bubble, [data-component=MessageBubble]", "[data-component=MessageComposer]"] },
  { id: "profile", hash: "profile", measure: [".back", ".header-circle", ".portrait-wrap", ".profile-header h1", ".lives-in", ".description", ".main-action", ".tabs", ".tabs button"] },
  { id: "add_contact", hash: "add_contact", measure: [".camera-area", ".scan-guide", ".scan-instruction", ".search-area input", ".or", ".manual-entry", ".task-close"] },
];

const props = ["fontFamily", "fontSize", "fontWeight", "lineHeight", "color", "backgroundColor", "borderRadius", "boxShadow", "padding", "opacity"];

async function main() {
  await mkdir(out, { recursive: true });
  const browser = await chromium.launch();
  const report = {};
  try {
    for (const [device, size] of Object.entries(DEVICES)) {
      for (const scheme of ["light", "dark"]) {
        const context = await browser.newContext({
          viewport: { width: size.width, height: size.height },
          deviceScaleFactor: size.scale,
          colorScheme: scheme,
          reducedMotion: "reduce",
          hasTouch: true,
          isMobile: device === "iphone",
        });
        await context.addInitScript((seed) => {
          try { Object.defineProperty(crypto, "randomUUID", { value: () => seed }); } catch {}
          try { localStorage.clear(); } catch {}
        }, SEED);
        const page = await context.newPage();
        for (const state of STATES) {
          if (only?.length && !only.includes(state.id)) continue;
          const url = new URL(base);
          url.searchParams.set("theme", scheme);
          url.hash = state.hash;
          await page.goto(url.href);
          await page.waitForLoadState("networkidle").catch(() => {});
          if (state.click) {
            await page.locator(state.click).first().click();
            await page.waitForTimeout(600);
          }
          await page.evaluate(() => document.fonts.ready);
          await page.waitForTimeout(400);
          const name = `${device}-${scheme}-${state.id}`;
          await page.screenshot({ path: path.join(out, `${name}.png`) });
          report[name] = await page.evaluate(({ selectors, props }) => {
            const result = {};
            for (const selector of selectors) {
              const elements = [...document.querySelectorAll(selector)].slice(0, 3);
              result[selector] = elements.map((element) => {
                const rect = element.getBoundingClientRect();
                const style = getComputedStyle(element);
                return {
                  rect: { x: Math.round(rect.x * 10) / 10, y: Math.round(rect.y * 10) / 10, width: Math.round(rect.width * 10) / 10, height: Math.round(rect.height * 10) / 10 },
                  text: (element.textContent ?? "").trim().replace(/\s+/g, " ").slice(0, 60),
                  style: Object.fromEntries(props.map((prop) => [prop, style[prop]])),
                };
              });
            }
            return result;
          }, { selectors: state.measure, props });
        }
        await context.close();
      }
    }
  } finally {
    await browser.close();
  }
  await writeFile(path.join(out, "geometry.json"), JSON.stringify(report, null, 1));
  console.log(`Web reference: ${Object.keys(report).length} screenshots and geometry in ${out}`);
}
await main();
