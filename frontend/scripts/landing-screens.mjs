#!/usr/bin/env node
// Makes the app pictures of the start page (LandingHeader) and "How it works" (HowItWorks) from the
// app's own demo screens. People, places and the map are invented and drawn here; nothing
// comes from real accounts, photos or map tiles. Run in E2B, from frontend/:
//   e2b-run -- bash -c "npx playwright install chromium && node scripts/landing-screens.mjs [name …]"
// LANDING_OUT=<folder> writes them elsewhere; the README keeps its own "posts" that way.
import { spawn } from "node:child_process";
import { mkdirSync, writeFileSync } from "node:fs";
import { chromium } from "@playwright/test";

const base = "http://127.0.0.1:5187", OUT = process.env.LANDING_OUT || "src/lib/components/landing", ONLY = process.argv.slice(2);
/** Drawn portraits (docs/ui/refined, board PhVisit), by the first letter of the demo person's name. */
const FACES = {
  L: "<rect width='100' height='100' fill='#4f7a48'/><path d='M24 56C20 22 38 14 50 14s30 8 26 42c-1 12-4 18-8 20H32c-4-2-7-8-8-20z' fill='#6b3a22'/><path d='M42 58h16v18H42z' fill='#f0c3a0'/><path d='M42 66c5 4 11 4 16 0v4c-5 4-11 4-16 0z' fill='#000' opacity='.12'/><path d='M12 100c2-19 16-27 30-28 4 6 12 6 16 0 14 1 28 9 30 28z' fill='#f6b18e'/><ellipse cx='50' cy='45' rx='18' ry='21' fill='#f0c3a0'/><path d='M33 40c8 0 20-3 25-11 3 7 7 10 10 12-1-14-8-20-18-20s-17 6-17 19z' fill='#6b3a22'/><circle cx='43' cy='46' r='2.1' fill='#2a1b14'/><circle cx='57' cy='46' r='2.1' fill='#2a1b14'/><path d='M43 55c4 4 10 4 14 0' fill='none' stroke='#2a1b14' stroke-width='2' stroke-linecap='round'/>",
  A: "<rect width='100' height='100' fill='#c98a3a'/><circle cx='32' cy='40' r='11' fill='#241712'/><circle cx='34' cy='28' r='11' fill='#241712'/><circle cx='44' cy='20' r='11' fill='#241712'/><circle cx='56' cy='19' r='11' fill='#241712'/><circle cx='66' cy='27' r='11' fill='#241712'/><circle cx='69' cy='39' r='11' fill='#241712'/><circle cx='29' cy='51' r='11' fill='#241712'/><circle cx='72' cy='51' r='11' fill='#241712'/><path d='M42 58h16v18H42z' fill='#c98d63'/><path d='M42 66c5 4 11 4 16 0v4c-5 4-11 4-16 0z' fill='#000' opacity='.12'/><path d='M12 100c2-19 16-27 30-28 4 6 12 6 16 0 14 1 28 9 30 28z' fill='#40619a'/><ellipse cx='50' cy='45' rx='18' ry='21' fill='#c98d63'/><path d='M33 36c4-3 9-2 12-5 4 3 9 1 12 4 3-1 7 0 10 3-2-10-9-15-17-15s-16 5-17 13z' fill='#241712'/><circle cx='43' cy='46' r='2.1' fill='#2a1b14'/><circle cx='57' cy='46' r='2.1' fill='#2a1b14'/><path d='M43 55c4 4 10 4 14 0' fill='none' stroke='#2a1b14' stroke-width='2' stroke-linecap='round'/>",
  S: "<rect width='100' height='100' fill='#7a4f8f'/><path d='M25 82C19 36 28 15 50 15s31 21 25 67z' fill='#c8853c'/><path d='M42 58h16v18H42z' fill='#f0c3a0'/><path d='M42 66c5 4 11 4 16 0v4c-5 4-11 4-16 0z' fill='#000' opacity='.12'/><path d='M12 100c2-19 16-27 30-28 4 6 12 6 16 0 14 1 28 9 30 28z' fill='#4f7a48'/><ellipse cx='50' cy='45' rx='18' ry='21' fill='#f0c3a0'/><path d='M33 42c3-9 11-10 17-17 6 7 14 8 17 17 0-14-8-20-17-20s-17 6-17 20z' fill='#c8853c'/><circle cx='43' cy='46' r='2.1' fill='#2a1b14'/><circle cx='57' cy='46' r='2.1' fill='#2a1b14'/><path d='M43 55c4 4 10 4 14 0' fill='none' stroke='#2a1b14' stroke-width='2' stroke-linecap='round'/>",
  J: "<rect width='100' height='100' fill='#8a6a2a'/><path d='M29 44C26 22 38 15 51 15c14 0 23 9 20 29l-4 6H33z' fill='#5a2f1c'/><path d='M42 58h16v18H42z' fill='#e8b893'/><path d='M42 66c5 4 11 4 16 0v4c-5 4-11 4-16 0z' fill='#000' opacity='.12'/><path d='M12 100c2-19 16-27 30-28 4 6 12 6 16 0 14 1 28 9 30 28z' fill='#b1523a'/><ellipse cx='50' cy='45' rx='18' ry='21' fill='#e8b893'/><path d='M32 38c8 1 24-2 30-9 3 3 5 6 6 11 1-14-7-21-18-21-12 0-19 7-18 19z' fill='#5a2f1c'/><circle cx='43' cy='46' r='2.1' fill='#2a1b14'/><circle cx='57' cy='46' r='2.1' fill='#2a1b14'/><path d='M43 55c4 4 10 4 14 0' fill='none' stroke='#2a1b14' stroke-width='2' stroke-linecap='round'/>",
  C: "<rect width='100' height='100' fill='#8a5468'/><circle cx='50' cy='15' r='10' fill='#1c1310'/><path d='M28 48C26 26 38 19 50 19s24 7 22 29l-4 8H32z' fill='#1c1310'/><path d='M42 58h16v18H42z' fill='#8d5a3b'/><path d='M42 66c5 4 11 4 16 0v4c-5 4-11 4-16 0z' fill='#000' opacity='.12'/><path d='M12 100c2-19 16-27 30-28 4 6 12 6 16 0 14 1 28 9 30 28z' fill='#7fc0b0'/><ellipse cx='50' cy='45' rx='18' ry='21' fill='#8d5a3b'/><path d='M33 38c6-1 13-5 17-12 4 7 11 11 17 12-1-10-8-16-17-16s-16 6-17 16z' fill='#1c1310'/><circle cx='43' cy='46' r='2.1' fill='#2a1b14'/><circle cx='57' cy='46' r='2.1' fill='#2a1b14'/><path d='M43 55c4 4 10 4 14 0' fill='none' stroke='#2a1b14' stroke-width='2' stroke-linecap='round'/>",
  M: "<rect width='100' height='100' fill='#40619a'/><path d='M29 44C26 22 38 15 51 15c14 0 23 9 20 29l-4 6H33z' fill='#2b211d'/><path d='M42 58h16v18H42z' fill='#f3cfb3'/><path d='M42 66c5 4 11 4 16 0v4c-5 4-11 4-16 0z' fill='#000' opacity='.12'/><path d='M12 100c2-19 16-27 30-28 4 6 12 6 16 0 14 1 28 9 30 28z' fill='#e7c65a'/><ellipse cx='50' cy='45' rx='18' ry='21' fill='#f3cfb3'/><path d='M32 38c8 1 24-2 30-9 3 3 5 6 6 11 1-14-7-21-18-21-12 0-19 7-18 19z' fill='#2b211d'/><circle cx='43' cy='46' r='2.1' fill='#2a1b14'/><circle cx='57' cy='46' r='2.1' fill='#2a1b14'/><path d='M43 55c4 4 10 4 14 0' fill='none' stroke='#2a1b14' stroke-width='2' stroke-linecap='round'/>",
};
const TILE = `<svg xmlns="http://www.w3.org/2000/svg" width="256" height="256"><rect width="256" height="256" fill="#dcd5cf"/><path d="M0 60C90 30 160 110 256 70M0 190C80 150 180 220 256 180M70 0C60 90 110 170 90 256M190 0C170 100 220 160 200 256" fill="none" stroke="#ffffff" stroke-width="12"/><path d="M110 105h50v40h-50z" fill="#c3dcc4"/></svg>`;
const CHAT = [["Lena", "Are you coming to the garden on Saturday?"], ["me", "Yes! I’ll bring the lamp we built 😊"], ["Lena", "Perfect. Jonas brings cake."], ["me", "Then I’m coming early."]];
const SCREENS = { event: "/?panel=event:crafting#events", person: "/?panel=profile:lena#people", chat: "/chats?panel=chat%3Alena",
  share: "/?panel=share#people", space: "/?panel=space:garden#spaces", posts: "/posts", project: "/people?panel=project:open-sketchbook" };
/** Stands in for demo photos and clips, which may be licensed. */
const SCENE = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 400 400" width="800" height="800"><path fill="#2f7d86" d="M0 0h400v400H0z"/><circle cx="300" cy="100" r="42" fill="#ffd166"/><path d="M0 270 110 140l80 90 70-80 140 140v110H0z" fill="#3f9a6e"/><path d="M0 330q120-40 230-10t170-20v100H0z" fill="#236a4b"/></svg>`;

const server = spawn("pnpm", ["dev"], { stdio: "ignore", detached: true, env: { ...process.env, VITE_SOCIALHUB_TEST: "1" } });
const browser = await chromium.launch();
try {
  for (let tries = 0; !(await fetch(`${base}/people`).then((r) => r.ok, () => false)); tries++) {
    if (tries > 300) throw new Error("The dev server did not start.");
    await new Promise((resolve) => setTimeout(resolve, 1000));
  }
  mkdirSync(OUT, { recursive: true });
  const context = await browser.newContext({ viewport: { width: 390, height: 844 }, deviceScaleFactor: 2, reducedMotion: "reduce", locale: "en-US" });
  await context.route(/tile\.openstreetmap\.org/, (route) => route.fulfill({ contentType: "image/svg+xml", body: TILE }));
  for (const [name, path] of Object.entries(SCREENS)) {
    if (ONLY.length && !ONLY.includes(name)) continue;
    const page = await context.newPage();
    const url = new URL(path, base);
    url.searchParams.set("design", "refined"); url.searchParams.set("theme", "dark");
    await page.goto(url.href);
    await page.waitForSelector(".app-shell .bottom-nav", { state: "attached", timeout: 90000 });
    await page.waitForTimeout(4000);
    await page.evaluate(({ faces, chat, name, scene }) => {
      for (const image of document.images) {
        if (/\.(webp|jpe?g|png)(\?|$)/.test(image.src) || image.src.startsWith("blob:")) { image.srcset = ""; image.src = `data:image/svg+xml,${encodeURIComponent(scene)}`; continue; }
        // The demo's pictures are a letter on a gradient.
        const letter = /^data:image\/svg/.test(image.src) && decodeURIComponent(image.src).match(/>([A-Z])</)?.[1];
        if (!letter) continue;
        image.src = `data:image/svg+xml,${encodeURIComponent(`<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100" width="400" height="400">${faces[letter] ?? faces.J}</svg>`)}`;
      }
      for (const video of document.querySelectorAll("video")) { video.removeAttribute("src"); video.replaceChildren(); video.load(); video.poster = `data:image/svg+xml,${encodeURIComponent(scene)}`; }
      const texts = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
      for (let node; (node = texts.nextNode());) if (node.data.startsWith("Demo conversation")) node.parentElement.style.visibility = "hidden"; else node.data = node.data.replace(/\bMarco\b/g, "Noah").replace("Neurodivergent Crafting Night", "Crafting Night").replace(/xHain[^·|]*/g, "The Workshop").replace("Hamburg", "By the river").replace(/\bBerlin\b/g, "Riverside");
      if (name === "chat") {
        const rows = [...document.querySelectorAll(".chat-message-row")];
        const own = rows.find((row) => row.dataset.own === "true") ?? rows.at(-1), other = rows.find((row) => row !== own);
        for (const [from, text] of chat) {
          const row = (from === "me" ? own : other).cloneNode(true);
          let words = row;
          for (let inner; (inner = [...words.children].find((child) => child.textContent.trim().length > 20));) words = inner;
          words.textContent = text;
          rows.at(-1).after(row); rows.push(row);
        }
      }
    }, { faces: FACES, chat: CHAT, name, scene: SCENE });
    await page.addStyleTag({ content: ".leaflet-control-attribution, .view-controls, [data-component='ViewControls'], [class*='attribution'] { display: none !important; }" });
    await page.waitForTimeout(800);
    const shown = await page.evaluate(() => [...document.querySelectorAll("body *")].filter((e) => !e.children.length && e.getBoundingClientRect().top < innerHeight).map((e) => e.textContent.trim()).filter(Boolean).join(" | "));
    console.log(name, shown);
    if (/xhain|berlin/i.test(shown)) throw new Error(`${name} shows a real place`);
    const shot = (await page.screenshot()).toString("base64");
    const webp = await page.evaluate(async (png) => {
      const image = new Image(); image.src = `data:image/png;base64,${png}`; await image.decode();
      const canvas = Object.assign(document.createElement("canvas"), { width: 450, height: 974 });
      const context = canvas.getContext("2d"); context.imageSmoothingQuality = "high"; context.drawImage(image, 0, 0, 450, 974);
      return canvas.toDataURL("image/webp", 0.82).split(",")[1];
    }, shot);
    writeFileSync(`${OUT}/${name}.webp`, Buffer.from(webp, "base64"));
    console.log(name, Math.round(webp.length * 0.75 / 1024), "KB");
    await page.close();
  }
} finally { await browser.close(); process.kill(-server.pid); }
