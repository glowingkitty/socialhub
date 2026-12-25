import { isRefined } from '../post-composer';
import { expect, test } from '@playwright/test';

// Composer fixes (owner request, 29 Nov 2026): a larger, filled-accent Post button that reads as
// the main action; an empty field that never scrolls; the 2,200-character limit with a counter
// from 2,000; and a camera that offers photo and video.
test.beforeEach(async ({ page }) => {
  await page.goto('/dev/preview/PostComposer?chrome=0');
  await expect(page.getByRole('form', { name: 'Create a post' })).toBeVisible();
});

test('Post is the clear main action once the draft has content', async ({ page }) => {
  const form = page.getByRole('form', { name: 'Create a post' });
  const post = form.getByRole('button', { name: 'Post', exact: true });
  await expect(post).toHaveCount(0);
  await form.getByRole('textbox', { name: 'Your post' }).fill('Hello');
  await expect(post).toBeEnabled();
  const box = (await post.boundingBox())!;
  const refined = await isRefined(page);
  expect(box.height).toBeGreaterThanOrEqual(refined ? 44 : 48);
  // The composer keeps one row (06bce903): Post is 96 px wide from a 368 px tools row, 62 px
  // below it (54 px under 259 px).
  const row = await form.locator('.composer-tools, .post-box-tools').evaluate((element) => {
    const style = getComputedStyle(element);
    return element.clientWidth - parseFloat(style.paddingLeft) - parseFloat(style.paddingRight);
  });
  expect(row).toBeGreaterThan(258);
  expect(box.width).toBeGreaterThanOrEqual(row >= 368 && !refined ? 96 : 62);
  const style = await post.evaluate((element) => {
    const accent = getComputedStyle(document.documentElement).getPropertyValue('--accent').trim();
    const probe = document.createElement('span');
    probe.style.color = accent;
    document.body.append(probe);
    const expected = getComputedStyle(probe).color;
    probe.remove();
    return { background: getComputedStyle(element).backgroundColor, expected, weight: getComputedStyle(element).fontWeight };
  });
  expect(style.background).toBe(style.expected);
  expect(Number(style.weight)).toBeGreaterThanOrEqual(600);
});

// Owner, build 14: post text never scrolls inside the field and is never cut, with or without focus.
test('the empty field never scrolls; it grows with all of its text and keeps it visible without focus', async ({ page }) => {
  const text = page.getByRole('form', { name: 'Create a post' }).getByRole('textbox', { name: 'Your post' });
  const scrollable = () => text.evaluate((element) => element.scrollHeight > element.clientHeight + 1 && getComputedStyle(element).overflowY !== 'hidden');
  expect(await scrollable()).toBe(false);
  await text.evaluate((element) => element.scrollTop = 40);
  expect(await text.evaluate((element) => element.scrollTop)).toBe(0);
  await text.focus();
  expect(await scrollable()).toBe(false);
  const open = (await text.boundingBox())!.height;
  await text.fill('one\ntwo\nthree\nfour\nfive');
  await expect.poll(async () => (await text.boundingBox())!.height).toBeGreaterThan(open);
  expect(await scrollable()).toBe(false);
  await text.fill(Array.from({ length: 30 }, (_, i) => `line ${i}`).join('\n'));
  await expect.poll(async () => (await text.boundingBox())!.height).toBeGreaterThan(30 * 20);
  expect(await scrollable()).toBe(false);
  const focused = (await text.boundingBox())!.height;
  // Focus leaves (a picker, a sheet, a tap elsewhere): the whole text stays, nothing collapses.
  await text.evaluate((element) => (element as HTMLTextAreaElement).blur());
  await expect.poll(async () => (await text.boundingBox())!.height).toBeGreaterThanOrEqual(focused - 1);
  expect(await scrollable()).toBe(false);
  await expect(text).toHaveValue(/line 29$/);
});

test('the counter appears near 2,200 characters and Post is blocked above it', async ({ page }) => {
  const form = page.getByRole('form', { name: 'Create a post' });
  const text = form.getByRole('textbox', { name: 'Your post' });
  const post = form.getByRole('button', { name: 'Post', exact: true });
  const count = form.locator('.composer-count');
  await text.fill('a'.repeat(1999));
  await expect(count).toHaveCount(0);
  await text.fill('a'.repeat(2000));
  await expect(count).toHaveText('2,000 / 2,200');
  await text.fill('a'.repeat(2200));
  await expect(count).toHaveText('2,200 / 2,200');
  await expect(post).toBeEnabled();
  await text.fill('a'.repeat(2205));
  await expect(form.getByRole('alert')).toHaveText('5 characters over the limit of 2,200. Shorten your post to share it.');
  await expect(text).toHaveAttribute('aria-invalid', 'true');
  await expect(post).toHaveCount(0);
});

test('the camera offers photo and video', async ({ page }) => {
  const form = page.getByRole('form', { name: 'Create a post' });
  // The button shows on devices with a camera (touch screens); the test browser has none.
  if (await isRefined(page)) {
    await form.getByRole('button', { name: 'Add to your post' }).click();
    await expect(page.getByRole('dialog', { name: 'Add to your post' }).getByRole('button', { name: 'Camera' })).toBeEnabled();
  } else await expect(form.locator('button.composer-camera')).toHaveAttribute('aria-label', 'Take a photo or video');
  const camera = form.locator('input[type=file][capture]');
  await expect(camera).toHaveAttribute('accept', 'image/*,video/*');
  await expect(camera).toHaveAttribute('capture', 'environment');
});

test('a public draft shows no general “public posts are checked” notice (the legal pages say it)', async ({ page }) => {
  await page.goto('/dev/preview/PostComposer?chrome=0&variant=aiLabelled');
  const form = page.getByRole('form', { name: 'Create a post' });
  await expect(form).toBeVisible();
  await expect(form.getByText(/checked against the/i)).toHaveCount(0);
  await expect(form.locator('.composer-public-note')).toHaveCount(0);
  // The per-media AI label stays.
  await expect(form.locator('[data-ai-check="ai"]')).toBeVisible();
});
