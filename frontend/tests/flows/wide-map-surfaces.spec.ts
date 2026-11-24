import { test } from '@playwright/test';
import { mockPlaces } from '../contact-helpers';
import { mapSections, runWideMapChecks } from '../../scripts/wide-map-checks.mjs';

for (const section of mapSections) {
  test(`${section} keeps one tiled surface while resizing and changing theme`, async ({ browser, baseURL }, info) => {
    test.skip(info.project.name !== 'laptop', 'One context covers all wide sizes.');
    test.setTimeout(60000);
    const context = await browser.newContext({ deviceScaleFactor: 2, reducedMotion: 'reduce' });
    try {
      const page = await context.newPage();
      await mockPlaces(page);
      await runWideMapChecks(page, section, baseURL!, async (screen: string, width: number, theme: string) => {
        await page.screenshot({ path: info.outputPath(`${screen}-${width}-${theme}.png`), scale: 'css' });
      });
    } finally {
      await context.close();
    }
  });
}
