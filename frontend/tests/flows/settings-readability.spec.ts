// Settings stay readable at a glance (owner, 23 Dec 2026: "this has to be ensured"). Every
// settings page, in English and German, at phone width:
// - uses the shared SettingsRow: no browser checkbox, radio or <select> is visible;
// - one short label, at most one short line under it, a short value: length limits per language;
// - the line under a label fits on one line;
// - labels in one card share one left edge;
// - no wall of text: no paragraph on the page itself is longer than WALL characters (longer
//   explanations go behind "Learn more" or into a sheet).
// Rules: docs/specs/settings-design.md. Apple: SettingsReadabilityTests (SocialHubKit).
import { expect, test, type Locator, type Page } from '@playwright/test';
import { readFileSync } from 'node:fs';

export const LIMITS = { label: 32, detail: 42, value: 18 };
const WALL = 140;
/**
 * Pages not on the shared row yet. Remove an id when its page is converted; never add one.
 * The list only shrinks (owner, 23 Dec 2026).
 */
const PENDING = new Set(['report-problem', 'account', 'plan', 'security', 'connected', 'appearance', 'ai', 'storage', 'backups', 'data', 'legal', 'removal', 'about']);

const strings = (lang: string) => JSON.parse(readFileSync(new URL(`../../src/lib/i18n/messages/${lang}/a11y.json`, import.meta.url), 'utf8'));
const settingsStrings = (lang: string) => JSON.parse(readFileSync(new URL(`../../src/lib/i18n/messages/${lang}/settings.json`, import.meta.url), 'utf8'));

async function openMenu(page: Page, lang: string) {
  await page.goto(`/?lang=${lang}#people`);
  const a11y = strings(lang);
  const menu = page.getByRole('dialog', { name: settingsStrings(lang).title });
  await expect(async () => {
    if (!(await menu.isVisible())) await page.locator(`button[aria-label="${a11y.openMenu}"]:visible,button[aria-label="${a11y.openSettings}"]:visible`).first().click();
    await expect(menu).toBeVisible({ timeout: 2_000 });
  }).toPass({ timeout: 15_000 });
  return menu;
}

/** Every rule above, for what is on screen in `scope`. */
async function checkPage(scope: Locator, where: string) {
  const report = await scope.evaluate((root, { limits, wall }) => {
    const problems: string[] = [];
    const visible = (el: Element) => { const r = el.getBoundingClientRect(); const s = getComputedStyle(el); return r.width > 0 && r.height > 0 && s.visibility !== 'hidden'; };
    for (const input of root.querySelectorAll<HTMLInputElement>('input[type=checkbox], input[type=radio], select')) {
      if (input.classList.contains('settings-row-input') || !visible(input)) continue;
      problems.push(`browser control: ${input.outerHTML.slice(0, 80)}`);
    }
    const text = (el: Element) => (el.textContent ?? '').trim();
    for (const [selector, limit] of [['.settings-row-label', limits.label], ['.settings-row-detail', limits.detail], ['.settings-row-value', limits.value]] as const) {
      for (const el of root.querySelectorAll(selector)) {
        // A person's or space's own name is what it is (the row shows it, nothing more).
        if (el.closest('[data-user-content]')) continue;
        if (text(el).length > limit) problems.push(`${selector} longer than ${limit}: "${text(el)}"`);
      }
    }
    for (const el of root.querySelectorAll<HTMLElement>('.settings-row-detail')) {
      const line = parseFloat(getComputedStyle(el).lineHeight) || 16;
      if (el.getBoundingClientRect().height > line * 1.5) problems.push(`detail wraps: "${text(el)}"`);
    }
    for (const card of root.querySelectorAll('.settings-rows[data-grouped]')) {
      const lefts = new Set([...card.querySelectorAll('.settings-row-label')].filter(visible).map((el) => Math.round(el.getBoundingClientRect().left)));
      if (lefts.size > 1) problems.push(`labels not on one left edge: ${[...lefts].join(', ')}`);
    }
    for (const p of root.querySelectorAll('p')) {
      if (p.closest('.settings-notice, dialog') || !visible(p)) continue;
      if (text(p).length > wall) problems.push(`wall of text (${text(p).length}): "${text(p).slice(0, 60)}…"`);
    }
    return problems;
  }, { limits: LIMITS, wall: WALL });
  expect(report, where).toEqual([]);
}

for (const lang of ['en', 'de']) {
  test(`settings pages are readable at a glance (${lang})`, async ({ page }, info) => {
    test.skip(info.project.name !== 'phone', 'The rules are about phone width.');
    const menu = await openMenu(page, lang);
    await checkPage(menu, `${lang}: menu`);
    const ids = await menu.locator('[data-settings-group]').evaluateAll((rows) => rows.map((row) => row.getAttribute('data-settings-group')!));
    expect(ids.length).toBeGreaterThan(10);
    for (const id of ids) {
      if (PENDING.has(id) || id === 'delete') continue;
      await menu.locator(`[data-settings-group="${id}"] button`).click();
      const pageBody = menu.locator(`[data-settings-page="${id}"]`);
      await expect(pageBody).toBeVisible();
      await checkPage(menu, `${lang}: ${id}`);
      await menu.locator('.settings-back').click();
    }
  });
}

test('the pending list only names pages that still exist', async ({ page }, info) => {
  test.skip(info.project.name !== 'phone', 'Once is enough.');
  const menu = await openMenu(page, 'en');
  const ids = new Set(await menu.locator('[data-settings-group]').evaluateAll((rows) => rows.map((row) => row.getAttribute('data-settings-group')!)));
  for (const id of PENDING) expect(ids.has(id) || id === 'plan', `pending page ${id} is gone: remove it from PENDING`).toBe(true);
});
