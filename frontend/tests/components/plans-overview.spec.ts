import { expect, test } from '@playwright/test';

const SIZES = { small: [320, 640], phone: [390, 844], ipad: [820, 1180], 'ipad-wide': [1180, 820], laptop: [1440, 900] } as const;
const open = (query = '') => `/dev/preview/PlansOverview?chrome=0&design=refined${query}`;

for (const [name, [width, height]] of Object.entries(SIZES)) for (const theme of ['dark', 'light']) {
  test(`the overview fits ${name} in ${theme}`, async ({ page }, info) => {
    test.skip(info.project.name !== 'phone', 'sets its own sizes');
    await page.setViewportSize({ width, height });
    await page.goto(open(`&theme=${theme}`));
    const overview = page.locator('.plans-overview');
    await expect(overview.getByRole('heading', { level: 1 })).toHaveText('Never lose your people');
    expect(await page.evaluate(() => document.documentElement.scrollWidth - window.innerWidth)).toBeLessThanOrEqual(0);
    // Everything in a picture keeps its distance to the card's edge, and its captions stay readable.
    const cut = await overview.locator('.po-art:visible').evaluateAll((arts) => arts.flatMap((art) => {
      const box = art.getBoundingClientRect();
      return [...art.querySelectorAll('*')].filter((part) => { const r = part.getBoundingClientRect(); return r.width && (r.left < box.left + 7 || r.right > box.right - 7 || r.top < box.top + 3 || r.bottom > box.bottom - 3); })
        .map((part) => { const r = part.getBoundingClientRect(); return `${art.getAttribute('data-art')} ${part.tagName}.${part.getAttribute('class')} ${[r.left - box.left, box.right - r.right, r.top - box.top, box.bottom - r.bottom].map(Math.round)}`; });
    }));
    await page.screenshot({ path: `test-results/plans-overview/${name}-${theme}-plus.png`, fullPage: true });
    if (width < 1000) {
      await overview.getByRole('radio', { name: 'Guest' }).click();
      await page.screenshot({ path: `test-results/plans-overview/${name}-${theme}-guest.png`, fullPage: true });
    }
    expect(cut).toEqual([]);
    const faint = await overview.locator('.po-art small').evaluateAll((texts) => texts.filter((text) => getComputedStyle(text).color !== getComputedStyle(text.parentElement!).color).length);
    expect(faint).toBe(0);
  });
}

test('a narrow page switches between the plans, a wide one shows both', async ({ page }, info) => {
  await page.goto(open());
  const overview = page.locator('.plans-overview');
  const guest = overview.getByRole('button', { name: 'Go on as a guest' }), plus = overview.getByRole('button', { name: 'Sign up for Plus' });
  if (info.project.name === 'laptop') {
    await expect(guest).toHaveCount(1);
    await expect(plus).toHaveCount(1);
    await expect(overview.getByRole('radio')).toHaveCount(0);
    return;
  }
  await expect(overview.getByRole('radio', { name: 'Plus' })).toBeChecked();
  await expect(plus).toBeInViewport({ ratio: 1 });
  await expect(guest).toHaveCount(0);
  await overview.getByRole('radio', { name: 'Guest' }).click();
  await expect(guest).toBeInViewport({ ratio: 1 });
  await expect(plus).toHaveCount(0);
  await expect(overview.getByRole('heading', { name: 'Only on this device' })).toBeVisible();
});

test('the numbers, the full table and what is said about files', async ({ page }, info) => {
  await page.goto(open());
  const overview = page.locator('.plans-overview');
  const row = (id: string) => overview.locator(`[data-number="${id}"] td`);
  for (const [id, values] of Object.entries({
    devices: ['This device only', 'All your devices'], group: ['5', '50'], posts: ['0', 'No limit'], photos: ['0', '45'],
    'file-size': ['10 MB', '100 MB'], 'file-time': ['7 days', '30 days'], backup: ['No', 'Yes'],
  })) await expect(row(id)).toHaveText(values);
  await expect(row('files')).toHaveCount(0);
  await overview.getByRole('button', { name: 'Compare everything' }).click();
  await expect(row('files')).toHaveText(['100 MB a day', '5 GB a month']);
  // The only gigabytes are what someone sends in a month; never a storage number.
  await expect(overview.locator('tr', { hasText: 'GB' })).toHaveCount(1);
  await page.screenshot({ path: `test-results/plans-overview/${info.project.name}-everything.png`, fullPage: true });
  // Files are not deleted on delivery for everyone yet: the page must not say so.
  await expect(overview).toContainText('deleted from our server at the latest after this time');
  await expect(overview).not.toContainText('Once everyone has received');
  await expect(overview).not.toContainText(/\b(Pro|Max|member|coming soon)\b/i);
});

test.describe('German', () => {
  test.use({ locale: 'de-AT' });
  test('German fits too', async ({ page }, info) => {
    await page.goto(open());
    await expect(page.locator('.plans-overview')).toContainText('In Zahlen');
    expect(await page.evaluate(() => document.documentElement.scrollWidth - window.innerWidth)).toBeLessThanOrEqual(0);
    await page.screenshot({ path: `test-results/plans-overview/${info.project.name}-de.png`, fullPage: true });
  });
});
