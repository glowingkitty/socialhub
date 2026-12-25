#!/usr/bin/env node
// Builds the refined design's boards and photographs them at their own size.
// Run in E2B:  e2b-run --cwd frontend -- node ../docs/ui/refined/shoot.mjs [board …]
// Result: frontend/test-results/refined/boards/<board>.png (never committed).
import { execFileSync } from "node:child_process";
import { cpSync, mkdirSync, mkdtempSync, readFileSync, rmSync } from "node:fs";
import { createRequire } from "node:module";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
// The README holds the one expected checksum.
const EXPECTED = readFileSync(join(here, "README.md"), "utf8").match(/\d+ boards [0-9a-f]{64}/)[0];
const repo = resolve(here, "../../..");
const work = mkdtempSync(join(tmpdir(), "refined-"));
const run = (command, args) => execFileSync(command, args, { encoding: "utf8", stdio: ["ignore", "pipe", "inherit"] });

// The design scripts need Python 3.12 or newer; the E2B image has 3.11, so uv brings one along.
run("python3", ["-m", "venv", join(work, "tools")]);
run(join(work, "tools/bin/python"), ["-m", "pip", "install", "--quiet", "uv"]);
const uv = join(work, "tools/bin/uv");
run(uv, ["venv", "--quiet", "--python", "3.12", join(work, "venv")]);
const python = join(work, "venv/bin/python");
run(uv, ["pip", "install", "--quiet", "--python", python, "segno==1.6.6"]);
const built = run(python, [join(here, "build.py"), repo, work]).trim().split("\n").at(-1);
if (built !== EXPECTED) throw new Error(`The design changed: ${built}`);
console.log(built);

const boards = JSON.parse(readFileSync(join(work, "refined/canvas.json"), "utf8")).boards;
const wanted = process.argv.slice(2);
const names = wanted.length ? wanted : Object.keys(boards).map((file) => file.replace(".dc.html", ""));
const unknown = names.filter((name) => !boards[`${name}.dc.html`]);
if (unknown.length) throw new Error(`No such board: ${unknown.join(", ")}`);

cpSync(join(here, "preview.py"), join(work, "refined/preview.py"));
const pages = join(work, "pages");
run(python, [join(work, "refined/preview.py"), pages, join(repo, "frontend/node_modules/@fontsource/lexend-deca/files"), ...names]);

const out = join(repo, "frontend/test-results/refined/boards");
mkdirSync(out, { recursive: true });
const { chromium } = createRequire(join(repo, "frontend/package.json"))("@playwright/test");
run("npx", ["--prefix", join(repo, "frontend"), "playwright", "install", "chromium"]);
const browser = await chromium.launch();
for (const name of names) {
  const { w, h } = boards[`${name}.dc.html`];
  const page = await browser.newPage({ viewport: { width: w, height: h }, deviceScaleFactor: 1 });
  await page.goto(pathToFileURL(join(pages, `${name}.html`)).href);
  await page.evaluate(() => document.fonts.ready);
  await page.screenshot({ path: join(out, `${name}.png`) });
  await page.close();
}
await browser.close();
rmSync(work, { recursive: true, force: true });
console.log(`${names.length} pictures in ${out}`);
