// Pictures of every email (docs/specs/emails.md), from the files the Rust examples test writes:
//   SOCIALHUB_EMAIL_RENDER_DIR=out cargo test -p socialhub-server --lib email::
//   node frontend/scripts/email-pictures.mjs out pictures
// Phone and desktop, light and dark. It also fails when an email scrolls sideways, asks a server
// for anything, or copies its code with a space.
import { mkdirSync, readdirSync } from 'node:fs';
import path from 'node:path';
import { pathToFileURL } from 'node:url';
import { chromium } from '@playwright/test';

const [source, target] = process.argv.slice(2).map((dir) => path.resolve(dir));
mkdirSync(target, { recursive: true });
const browser = await chromium.launch();
const problems = [];
const files = readdirSync(source).filter((file) => file.endsWith('.html')).sort();
for (const [device, width] of [['phone', 390], ['small', 320], ['desktop', 900]]) {
  for (const scheme of ['light', 'dark']) {
    const page = await browser.newPage({ viewport: { width, height: 300 }, colorScheme: scheme, deviceScaleFactor: 2 });
    page.on('request', (request) => {
      if (/^https?:/.test(request.url())) problems.push(`${request.url()} requested`);
    });
    for (const file of files) {
      const name = `${file.slice(0, -5)}-${device}-${scheme}`;
      await page.goto(pathToFileURL(path.join(source, file)).href);
      await page.evaluate(() => document.fonts.ready);
      const found = await page.evaluate(() => {
        const code = document.querySelector('td[style*="user-select"]');
        let copied = null;
        if (code) {
          getSelection().selectAllChildren(code);
          copied = getSelection().toString();
          getSelection().removeAllRanges();
        }
        return { wide: document.documentElement.scrollWidth > innerWidth, copied };
      });
      if (found.wide) problems.push(`${name}: wider than the screen`);
      if (found.copied !== null && !/^\d{6}$/.test(found.copied)) problems.push(`${name}: copies "${found.copied}"`);
      if (device !== 'small') await page.screenshot({ path: path.join(target, `${name}.png`), fullPage: true });
    }
    await page.close();
  }
}
await browser.close();
console.log(`${files.length} emails, ${problems.length} problems`);
for (const problem of problems) console.error(problem);
process.exit(problems.length ? 1 : 0);
