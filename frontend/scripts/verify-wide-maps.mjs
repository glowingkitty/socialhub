import { mkdir, writeFile } from "node:fs/promises";
import path from "node:path";
import { chromium } from "@playwright/test";
import { mapSections, runWideMapChecks } from "./wide-map-checks.mjs";

const [base, output] = process.argv.slice(2);
if (!base || !output) throw new Error("Pass the fixture build URL and a screenshot folder.");
await mkdir(output, { recursive: true });
const browser = await chromium.launch();
const captures = [];
try {
  const context = await browser.newContext({ deviceScaleFactor: 2, reducedMotion: "reduce" });
  for (const section of mapSections) {
    const page = await context.newPage();
    try {
      await runWideMapChecks(page, section, base, async (screen, width, theme) => {
        const file = path.join(output, `${screen}-${width}-${theme}.jpg`);
        await page.screenshot({ path: file, scale: "css", quality: 90, animations: "disabled" });
        captures.push({ screen, width, theme, file });
      });
    } finally {
      await page.close();
    }
  }
} finally {
  await browser.close();
}
await writeFile(path.join(output, "coverage.json"), JSON.stringify({ base, captures }, null, 2) + "\n");
console.log(`Verified and captured ${captures.length} map states.`);
