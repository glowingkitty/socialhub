// Renders the committed report to $SOCIALHUB_OUT (run in E2B from frontend/).
import { chromium } from '@playwright/test';
const browser = await chromium.launch();
const page = await browser.newPage();
await page.goto(new URL('../../../docs/reports/summary-model-comparison.html', import.meta.url).href);
await page.pdf({ path: `${process.env.SOCIALHUB_OUT}/summary-models.pdf`, format: 'A4', margin: { top: '14mm', bottom: '14mm', left: '12mm', right: '12mm' } });
await browser.close();
