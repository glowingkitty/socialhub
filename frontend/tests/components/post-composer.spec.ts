import { expectAudience, isRefined, openPlaces } from '../post-composer';
import { expect, test } from '@playwright/test';
import { preview } from '../helpers';

test('bare composer has keyboard-operable icon controls and expands smoothly', async ({ page }) => {
  await page.addInitScript(() => {
    navigator.geolocation.getCurrentPosition = (_success, failure) => failure?.({
      code: 1,
      message: 'Permission denied',
      PERMISSION_DENIED: 1,
      POSITION_UNAVAILABLE: 2,
      TIMEOUT: 3,
    });
  });
  await page.goto('/dev/preview/PostComposer?chrome=0');
  const form = page.getByRole('form', { name: 'Create a post' });
  const text = form.getByRole('textbox', { name: 'Your post' });
  const post = form.getByRole('button', { name: 'Post', exact: true });
  const refined = await isRefined(page);
  const audience = form.getByRole('button', refined ? { name: 'Met', exact: true } : { name: 'Audience: Met' });
  const location = form.getByRole('button', { name: 'Add location' });
  await expect(text).toBeVisible();
  await expect(post).toHaveCount(0);
  await expect(form.locator('details, select')).toHaveCount(0);
  const collapsed = await text.boundingBox();
  await text.focus();
  await expect.poll(async () => (await text.boundingBox())!.height).toBeGreaterThan(collapsed!.height);
  await expect(text).toHaveCSS('transition-duration', '0s');
  for (const button of [audience, location, form.getByRole('button', { name: refined ? 'Add to your post' : 'Add', exact: true })]) {
    const bounds = await button.boundingBox();
    // The refined row is a little smaller while writing, so Post fits beside it (PostBoxTools);
    // its audience buttons take touches 5px above and below themselves.
    const own = refined ? button === audience ? 34 : 36 : 44;
    expect(bounds!.width).toBeGreaterThanOrEqual(own);
    expect(bounds!.height).toBeGreaterThanOrEqual(own);
  }

  if (!refined) {
    await audience.press('Enter');
    await expect(form.locator('.composer-audience')).toHaveAttribute('aria-expanded', 'true');
  }
  await form.getByRole('button', { name: 'Close friends', exact: true }).press('Enter');
  await expectAudience(form, 'Close friends');
  await location.press('Enter');
  if (refined) await page.getByRole('dialog', { name: 'Add a place' }).getByRole('button', { name: /^Only the city: Berlin/ }).press('Enter');
  else {
    await expect(form.getByRole('textbox', { name: 'Where is this post from?' })).toBeFocused();
    await form.getByRole('button', { name: 'Just the city · Berlin', exact: true }).press('Enter');
  }
  await form.getByRole('button', { name: 'Remove location Berlin' }).press('Enter');
  await expect(form.getByRole('button', { name: 'Remove location Berlin' })).toHaveCount(0);
  await text.fill('   ');
  await expect(post).toHaveCount(0);
  await text.fill('A post');
  await expect(post).toBeEnabled();
});

test('a photo position opens the map and search without selecting a place', async ({ page }) => {
  await preview(page, 'PostComposer', 'photoLocation');
  const places = await openPlaces(page.getByRole('form', { name: 'Create a post' }));
  await expect(places.getByRole('textbox', { name: 'Where is this post from?' }).or(places.getByRole('searchbox'))).toBeVisible();
  await expect(page.getByLabel('Selected place')).toHaveCount(0);
  await expect(page.getByRole('button', { name: /^Remove location/ })).toHaveCount(0);
});

test('narrow composer scrolls attachments in one row and fits all toolbar actions', async ({ page }) => {
  await page.setViewportSize({ width: 320, height: 750 });
  await preview(page, 'PostComposer', 'composerCompact');
  const media = page.getByRole('list', { name: 'Attachments' });
  await expect(media.getByRole('listitem')).toHaveCount(5);
  expect(await media.evaluate((row) =>
    row.scrollWidth > row.clientWidth && new Set([...row.children].map((tile) => tile.getBoundingClientRect().top)).size === 1,
  )).toBe(true);
  await expect(media.getByRole('button', { name: 'Remove photo' })).toHaveCount(5);
  const toolbar = page.getByRole('group', { name: 'Post attachments and audience' });
  const audience = toolbar.getByRole('button', { name: 'Audience: Everyone' });
  const post = toolbar.getByRole('button', { name: 'Post', exact: true });
  await expect(post).toBeEnabled();
  // Measured once the row has settled (fonts and wrapping can still move it right after render).
  await expect.poll(() => toolbar.evaluate((row) => row.scrollWidth - row.clientWidth)).toBe(0);
  await expect.poll(async () => {
    const [audienceRect, postRect] = await Promise.all([audience.boundingBox(), post.boundingBox()]);
    return Math.abs(audienceRect!.y + audienceRect!.height / 2 - postRect!.y - postRect!.height / 2);
  }).toBeLessThan(2);
  expect(await post.evaluate((button) => getComputedStyle(button).backgroundColor))
    .not.toBe(await audience.evaluate((button) => getComputedStyle(button).backgroundColor));

  await audience.click();
  const refined = await isRefined(page);
  const sheet = page.getByRole('dialog', { name: refined ? 'Who can see it?' : 'Choose audience' });
  await expect(sheet.getByRole('button', { name: refined ? 'Met' : 'People I’ve met' })).toBeVisible();
  if (refined) {
    // The refined box has its profiles below the text, each with its own problem.
    await page.keyboard.press('Escape');
    await expect(sheet).toHaveCount(0);
    await expect(page.locator('[data-note-for=ch_mastodon]')).toBeVisible();
    return;
  }
  await expect(sheet.getByRole('heading', { name: 'Also post to your connected accounts' })).toBeVisible();
  await expect(sheet.getByText('Mastodon turned off', { exact: false })).toBeVisible();
  await expect(sheet.getByText('Add to Buffer queue')).toHaveCount(0);
  await page.keyboard.press('Escape');
  await expect(sheet).toHaveCount(0);
  await expect(audience).toBeFocused();
});
