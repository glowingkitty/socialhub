import { expect, test } from '@playwright/test';

// Learn more (docs/specs/learn-more.md): one section per use case with the real app UI and one
// quiet Privacy link that opens a short sheet for that topic.
test('Learn more shows the use cases in order, each with the app UI and one Privacy link', async ({ page }) => {
  await page.goto('/dev/preview/LearnMorePage?chrome=0');
  const main = page.locator('[data-component="LearnMorePage"]');
  await expect(main.getByRole('heading', { level: 1, name: 'Stay in touch with the people you meet' })).toBeVisible();
  expect(await main.getByRole('heading', { level: 2 }).allTextContents()).toEqual([
    'Meet and connect', 'Remember where you met', 'Chat and call', 'Share posts', 'Find events', 'Discover spaces', 'Start projects', 'Want to try it?',
  ]);
  const sections = main.locator('.lm-use');
  await expect(sections).toHaveCount(7);
  for (let i = 0; i < 7; i += 1) {
    await expect(sections.nth(i).getByRole('button', { name: 'Privacy' }).locator('svg')).toBeVisible();
    await expect(sections.nth(i).getByRole('button', { name: 'Privacy' })).toHaveCount(1);
    await expect(sections.nth(i).locator('.lm-screen [data-component]').first()).toBeAttached();
  }
  await expect(main.locator('.lm-sample')).toHaveText(Array(7).fill('Invented example'));
  await expect(sections.nth(1)).toContainText('Sample Robot Meetup');
  for (const src of await main.locator('.lm-screen img').evaluateAll((all) => all.map((img) => (img as HTMLImageElement).src)))
    expect(src).not.toMatch(/\/(images|photo)\//);
  expect(await main.evaluate((layer) => layer.scrollWidth <= layer.clientWidth)).toBe(true);
});

test('a Privacy link opens a short sheet with technical details one level deeper', async ({ page }) => {
  await page.goto('/dev/preview/LearnMorePage?chrome=0');
  await page.locator('#lm-remember').getByRole('button', { name: 'Privacy' }).click();
  const sheet = page.getByRole('dialog', { name: 'Privacy: Remember where you met' });
  await expect(sheet).toBeVisible();
  for (const row of ['What we process', 'Who can see it', 'More privacy', 'What we can’t protect against'])
    await expect(sheet.getByRole('heading', { level: 3, name: row })).toBeVisible();
  await expect(sheet).toContainText('we can’t read them');
  await expect(sheet.getByRole('link').first()).toBeHidden();
  await sheet.getByText('Technical details').click();
  const links = sheet.locator('.lm-sources a');
  await expect(links.first()).toBeVisible();
  for (const href of await links.evaluateAll((all) => all.map((a) => (a as HTMLAnchorElement).href))) expect(href).toMatch(/^https:\/\/github\.com\/glowingkitty\/socialhub\/(blob|tree)\/main\/[^#]+$/);
  await expect(sheet.locator('.lm-data[data-type="met"]')).toContainText('when you connected');
  await page.keyboard.press('Escape');
  await expect(sheet).toHaveCount(0);
  await expect(page.locator('[data-component="LearnMorePage"]')).toBeVisible();
});

test('the Chat and call sheet links to the privacy settings', async ({ page }) => {
  await page.goto('/dev/preview/LearnMorePage?chrome=0');
  await page.locator('#lm-chats').getByRole('button', { name: 'Privacy' }).click();
  await expect(page.getByRole('dialog', { name: 'Privacy: Chat and call' }).getByRole('button', { name: 'Open the setting' })).toBeVisible();
});

test('the close button and Escape leave the explainer', async ({ page }) => {
  await page.goto('/dev/preview/LearnMorePage?chrome=0');
  await page.evaluate(() => {
    (window as unknown as { closes: number }).closes = 0;
    window.addEventListener('preview-close', () => { (window as unknown as { closes: number }).closes += 1; });
  });
  const closes = () => page.evaluate(() => (window as unknown as { closes: number }).closes);
  await page.getByRole('button', { name: 'Close and go back to the app' }).click();
  await expect.poll(closes).toBe(1);
  await page.keyboard.press('Escape');
  await expect.poll(closes).toBe(2);
});

test('German shows the same page translated', async ({ page }) => {
  await page.goto('/dev/preview/LearnMorePage?chrome=0&lang=de');
  await expect(page.getByRole('heading', { level: 2, name: 'Treffen und verbinden' })).toBeVisible();
  await expect(page.locator('#lm-connect').getByRole('button', { name: 'Privatsphäre' })).toBeVisible();
});
