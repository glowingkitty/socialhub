// No browser radio button or checkbox in any component preview at 390 px (owner, 23 Dec 2026;
// docs/specs/settings-design.md). Switches, choices and options use the shared SettingsRow,
// which keeps the real input invisible inside the row.
import { expect, test } from '@playwright/test';
import { readdirSync } from 'node:fs';

test.use({ viewport: { width: 390, height: 844 } });

/**
 * Previews that still draw a browser control (from before the rule). Convert them to the shared
 * row and remove them here; never add one. The test fails when one of them is fixed but still
 * listed, so the list only shrinks.
 */
const PENDING = new Set<string>([
  'AutoDownloadSettings', 'ChatHistorySettings', 'CommunityCreateSheet', 'CommunityReviewSettings', 'CrosspostPicker',
  'GroupJoinPanel', 'LocalProfileForm', 'PostPoll', 'ProfileLinkPanel', 'RemovalRequestForm', 'ReportDialog', 'SecuritySettings',
]);

const components = readdirSync(new URL('../../src/lib/components/', import.meta.url))
  .filter((file) => file.endsWith('.preview.ts')).map((file) => file.replace('.preview.ts', '')).sort();

const offenders = async (page: import('@playwright/test').Page) => page.evaluate(() => [...document.querySelectorAll<HTMLInputElement>('input[type=checkbox], input[type=radio]')]
  .filter((input) => {
    if (input.classList.contains('settings-row-input')) return false;
    const box = input.getBoundingClientRect();
    const style = getComputedStyle(input);
    return box.width > 2 && box.height > 2 && style.visibility !== 'hidden' && Number(style.opacity) > 0.05;
  }).length);

// One test per preview, so each has its own timeout and they run in parallel.
for (const component of components) {
  test(`${component}: no browser radio or checkbox`, async ({ page }, info) => {
    test.skip(info.project.name !== 'phone', 'One viewport is enough.');
    await page.goto(`/dev/preview/${component}?chrome=0&palette=terracotta&width=390`);
    await page.locator('[data-preview-ready="true"]').waitFor({ state: 'attached', timeout: 15_000 }).catch(() => undefined);
    const raw = await offenders(page);
    if (PENDING.has(component)) expect(raw, `${component} is fixed: remove it from PENDING`).toBeGreaterThan(0);
    else expect(raw, `${component} shows a browser radio or checkbox; use SettingsRow`).toBe(0);
  });
}
