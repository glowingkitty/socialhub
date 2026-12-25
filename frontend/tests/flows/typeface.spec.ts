import { test, expect, type Page } from '@playwright/test';
import { mockPlaces } from '../contact-helpers';

// Every text uses Lexend Deca, and the font really loads (no system fallback).

async function families(page: Page, selectors: string[]) {
  return page.evaluate((selectors) => {
    const result: Record<string, string> = {};
    for (const selector of selectors) {
      const element = document.querySelector(selector);
      if (element) result[selector] = getComputedStyle(element).fontFamily;
    }
    return result;
  }, selectors);
}
const lexend = (value: string) => /^"?Lexend Deca"?/.test(value);

test('Lexend Deca loads and is used for headings, body, controls, nav, maps and panels', async ({ page }) => {
  await mockPlaces(page);
  await page.goto('/#people');
  await page.evaluate(() => document.fonts.ready);
  // Loaded faces, not just declared: regular, medium, semibold and bold.
  const loaded = await page.evaluate(async () => {
    await Promise.all(['400', '500', '600', '700'].map((weight) => document.fonts.load(`${weight} 16px "Lexend Deca"`)));
    return [...document.fonts].filter((face) => face.family.replace(/"/g, '') === 'Lexend Deca' && face.status === 'loaded').map((face) => face.weight);
  });
  for (const weight of ['400', '500', '600', '700']) expect(loaded).toContain(weight);

  await page.getByRole('button', { name: 'Search and filter' }).click();
  const people = await families(page, ['body', '.group-kicker, .section-kicker', '.group-heading h2', '.profile-card strong', 'nav a span', '.filter-panel h2', '.filter-panel input', '.filter-panel button', '.filter-panel select']);
  await page.getByRole('button', { name: 'Close filters' }).click();
  await page.goto('/#events');
  await expect(page.locator('.leaflet-container').first()).toBeVisible();
  const events = await families(page, ['.gathering strong', '.gathering .metadata', '.leaflet-container', '.leaflet-control-attribution', '.community-pin-label']);
  await page.goto('/?panel=chat:' + (await page.evaluate(() => JSON.parse((globalThis as any).__shStored('socialhub-ui-demo-v1') ?? '{"conversations":[]}').conversations[0]?.id ?? 'x')) + '#chats');
  const chat = await families(page, ['textarea', '.composer .send']);
  const all = { ...people, ...events, ...chat };
  expect(Object.keys(all).length).toBeGreaterThan(10);
  const wrong = Object.entries(all).filter(([, value]) => !lexend(value));
  expect(wrong, JSON.stringify(wrong)).toEqual([]);
  // No stylesheet rule names another typeface. The design tokens (c9ec90fc) name it once as
  // --font-family, which must itself be Lexend Deca.
  const others = await page.evaluate(() => {
    const found: string[] = [];
    const token = getComputedStyle(document.documentElement).getPropertyValue('--font-family').trim();
    if (!/^"?Lexend Deca"?/.test(token)) found.push(`--font-family: ${token}`);
    for (const sheet of [...document.styleSheets]) {
      let rules: CSSRuleList;
      try { rules = sheet.cssRules; } catch { continue; }
      for (const rule of [...rules]) {
        const style = (rule as CSSStyleRule).style;
        const family = style?.fontFamily;
        if (family && !/^(inherit|var\(--font-family\)|"?Lexend Deca"?.*)$/.test(family) && !(rule as CSSStyleRule).selectorText?.includes('leaflet')) found.push(`${(rule as CSSStyleRule).selectorText}: ${family}`);
      }
    }
    return found;
  });
  expect(others).toEqual([]);
});
