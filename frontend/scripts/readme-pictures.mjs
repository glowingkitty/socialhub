#!/usr/bin/env node
// Draws every picture of README.md and docs/*/README.md into docs/pictures/. Change a text here, then
// run in E2B, from frontend/ (names are optional; without them everything is drawn):
//   e2b-run -- bash -c "npx playwright install chromium && node scripts/readme-pictures.mjs [name …]"
// The app screens come from scripts/landing-screens.mjs (invented people and places).
// Every sentence is a promise: check it against the code and docs/legal/privacy-policy.md first,
// and keep the alt text in the Markdown saying the same as the picture.
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { chromium } from "@playwright/test";
import { LUCIDE } from "../src/lib/design/generated/lucide.ts";
import { DIAGRAMS } from "./readme-diagrams.mjs";

const frontend = join(dirname(fileURLToPath(import.meta.url)), "..");
const OUT = join(frontend, "../docs/pictures");
const file = (path, type) => `data:${type};base64,${readFileSync(join(frontend, path)).toString("base64")}`;
/** The start page's app screens. "posts" is a newer one without a real city:
 *  LANDING_OUT=../docs/pictures/screens node scripts/landing-screens.mjs posts */
const screen = (name) => file(name === "posts" ? "../docs/pictures/screens/posts.webp" : `src/lib/components/landing/${name}.webp`, "image/webp");
const fonts = [400, 500, 600, 700].map((weight) => `@font-face{font-family:Lexend;font-weight:${weight};src:url(${file(`node_modules/@fontsource/lexend-deca/files/lexend-deca-latin-${weight}-normal.woff2`, "font/woff2")})}`).join("");

const SERVER = [["rect", { x: "2", y: "2", width: "20", height: "8", rx: "2" }], ["rect", { x: "2", y: "14", width: "20", height: "8", rx: "2" }], ["path", { d: "M6 6h.01M6 18h.01" }]];
export const icon = (name, size = 24, stroke = 2) => `<svg viewBox="0 0 24 24" width="${size}" height="${size}" fill="none" stroke="currentColor" stroke-width="${stroke}" stroke-linecap="round" stroke-linejoin="round">${(name === "server" ? SERVER : LUCIDE[name]).map(([tag, attributes]) => `<${tag} ${Object.entries(attributes).map(([key, value]) => `${key}="${value}"`).join(" ")}/>`).join("")}</svg>`;

const base = `${fonts}*{box-sizing:border-box;margin:0}html,body{background:transparent}body{width:max-content;font-family:Lexend;-webkit-font-smoothing:antialiased}svg,img{display:block;flex:none}`;
const phone = (src, width, style = "") => `<div style="width:${width}px;border:${width / 32}px solid #0a0706;border-radius:${width * .155}px;overflow:hidden;background:#0a0706;box-shadow:0 0 0 1px rgb(255 241 231/.22),0 16px 38px rgb(0 0 0/.45);${style}"><img src="${src}" style="width:100%;border-radius:${width * .12}px"></div>`;

/** The top of the start page: brown in both themes. */
function header(narrow) {
  const u = narrow ? .92 : 1.12, at = (left, top, width, turn) => `position:absolute;left:${left * u}px;top:${top * u}px;transform:rotate(${turn}deg)`;
  const screens = `<div style="position:relative;width:${358 * u}px;height:${256 * u}px;overflow:hidden;flex:none;-webkit-mask-image:linear-gradient(#000 72%,transparent)">
    ${phone(screen("event"), 128 * u, at(14, 44, 128, -7))}${phone(screen("chat"), 128 * u, at(216, 44, 128, 7))}${phone(screen("person"), 150 * u, at(104, 8, 150, 0))}</div>`;
  const words = `<div style="display:flex;align-items:center;gap:12px;${narrow ? "justify-content:center" : ""}"><img src="${file("src/lib/components/landing/icon.webp", "image/webp")}" width="44" height="44" style="border-radius:10px"><span style="font-size:22px;font-weight:600">SocialHub</span></div>
    <div style="font-size:${narrow ? 28 : 38}px;line-height:1.18;font-weight:700;padding-top:16px;letter-spacing:-.01em;text-wrap:balance">Stay in touch with the people you meet</div>
    <div style="font-size:17px;padding-top:10px;color:#f3ddcf">Private. No ads, no bots.</div>`;
  const box = "color:#fff1e7;background:linear-gradient(#8a4a32,#5a3023 60%,#3a2019);overflow:hidden;";
  return narrow
    ? `<div style="${box}width:358px;border-radius:20px;padding:24px 14px 0;text-align:center">${words}<div style="padding-top:14px">${screens}</div></div>`
    : `<div style="${box}width:880px;border-radius:26px;padding:28px 26px 0 42px;display:flex;align-items:center;gap:20px"><div style="flex:1;padding-bottom:28px">${words}</div>${screens}</div>`;
}

const button = (text, main) => `<div style="padding:3px 0"><div style="height:44px;padding:0 20px;border-radius:22px;display:flex;align-items:center;font-size:15px;font-weight:600;white-space:nowrap;background:${main ? "#f6b18e" : "#5a3326"};color:${main ? "#2a1610" : "#fff1e7"}">${text}</div></div>`;

/** The seven topics of "How it works", word for word (frontend/src/lib/i18n/messages/en/howItWorks.json). */
const words = JSON.parse(readFileSync(join(frontend, "src/lib/i18n/messages/en/howItWorks.json"), "utf8"));
const TOPICS = [["connect", "#5a3326", "share"], ["met", "#2c4a34", "person"], ["chat", "#4d2d1c", "chat"], ["events", "#53305a", "event"], ["spaces", "#2a4766", "space"], ["posts", "#1f474c", "posts"], ["projects", "#43367a", "project"]];
const topic = ([id, tint, picture], width, narrow) => `<div style="width:${width}px;height:${narrow ? 316 : 372}px;border-radius:${narrow ? 18 : 22}px;overflow:hidden;color:#fff1e7;background:linear-gradient(${tint},#241b17)">
  <div style="height:${narrow ? 180 : 262}px;padding-top:${narrow ? 14 : 18}px;display:flex;justify-content:center;overflow:hidden">${phone(screen(picture), narrow ? 118 : 184)}</div>
  <div style="position:relative;height:100%;padding:${narrow ? "12px 12px" : "14px 18px"};background:#2b201b"><div style="font-size:${narrow ? 14.5 : 17}px;line-height:1.25;font-weight:600">${words[`${id}Title`]}</div><div style="font-size:${narrow ? 12.5 : 14.5}px;line-height:1.38;color:#f0e4da;padding-top:4px">${words[`${id}Body`]}</div></div></div>`;

const PICTURES = { "header": header(false), "header-phone": header(true),
  "button-web": button("Open the web app", true), "button-iphone": button("Try the iPhone beta"), "button-built": button("How it’s built") };
TOPICS.forEach((entry, index) => {
  PICTURES[`topic-${entry[0]}`] = topic(entry, index < 3 ? 264 : 400, false);
  PICTURES[`topic-${entry[0]}-phone`] = topic(entry, 160, true);
});
for (const [name, draw] of Object.entries(DIAGRAMS)) for (const theme of ["light", "dark"]) PICTURES[`${name}-${theme}`] = draw(theme === "dark", icon);

const wanted = process.argv.slice(2);
const unknown = wanted.filter((name) => !Object.keys(PICTURES).some((key) => key.startsWith(name)));
if (unknown.length) throw new Error(`No picture named ${unknown.join(", ")}`);
mkdirSync(OUT, { recursive: true });
const browser = await chromium.launch();
try {
  const page = await browser.newPage({ viewport: { width: 1000, height: 1200 }, deviceScaleFactor: 2 });
  for (const [name, html] of Object.entries(PICTURES)) {
    if (wanted.length && !wanted.some((start) => name.startsWith(start))) continue;
    await page.setContent(`<style>${base}</style>${html}`);
    await page.evaluate(() => Promise.all([document.fonts.ready, ...[...document.images].map((image) => image.decode())]));
    const cut = await page.evaluate(() => [...document.querySelectorAll("[data-fit]")].filter((e) => e.scrollWidth > e.clientWidth + 1).map((e) => e.textContent));
    if (cut.length) throw new Error(`${name}: text does not fit: ${cut.join(" | ")}`);
    const png = (await page.locator("body > div").screenshot({ omitBackground: true })).toString("base64");
    // Playwright writes PNG only; the page turns it into WebP.
    const webp = await page.evaluate(async (data) => {
      const image = new Image(); image.src = `data:image/png;base64,${data}`; await image.decode();
      const canvas = Object.assign(document.createElement("canvas"), { width: image.width, height: image.height });
      canvas.getContext("2d").drawImage(image, 0, 0);
      return canvas.toDataURL("image/webp", .9).split(",")[1];
    }, png);
    writeFileSync(join(OUT, `${name}.webp`), Buffer.from(webp, "base64"));
    console.log(name, Math.round(webp.length * .75 / 1024), "KB");
  }
} finally { await browser.close(); }
