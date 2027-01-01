import { chromium, type FullConfig } from '@playwright/test';

/**
 * Opens one component preview before the first test. Vite compiles the pages on their first visit: on a fresh machine that
 * took most of the 8 seconds the first two tests have, and now and then more (1 Jan 2027). The tests keep their limits.
 */
export default async function warmUp(config: FullConfig) {
  if (!config.webServer) return;
  const browser = await chromium.launch();
  try {
    const page = await browser.newPage();
    await page.goto('http://127.0.0.1:5187/dev/preview/PostsOverview?chrome=0', { timeout: 60_000 });
    await page.locator('[data-preview-ready="true"]').waitFor({ state: 'attached', timeout: 60_000 });
  } catch (error) {
    // The tests themselves say what is wrong with a page that doesn't open.
    console.log(`Warm-up: ${(error as Error).message.split('\n')[0]}`);
  } finally {
    await browser.close();
  }
}
