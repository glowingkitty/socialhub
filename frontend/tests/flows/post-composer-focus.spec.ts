import { chooseAudience, isRefined, openPlaces, openPostAttachmentChooser } from '../post-composer';
import { expect, test, type Page } from '@playwright/test';

// Leaving the post composer (owner bug, 3 Dec 2026): a press outside or scrolling it out of view
// blurs the field (the iOS keyboard closes) and collapses the composer; a typed draft stays.
// Runs at phone (390×844) and laptop (1440×900) sizes (playwright.config.ts projects).

/**
 * iOS Safari keeps a focused field focused when non-focusable content is tapped: the browser
 * never blurs it. Emulate that by cancelling the default focus change of presses outside the
 * composer (the composer itself must blur the field), and Safari's "a pressed button takes no
 * focus" inside it (focus leaves for the body, as on macOS Safari).
 */
async function emulateSafariFocus(page: Page) {
  await page.evaluate(() => document.addEventListener('mousedown', (event) => {
    const target = event.target as Element;
    if (target.closest('[data-post-composer] button')) {
      event.preventDefault();
      (document.activeElement as HTMLElement | null)?.blur();
    } else if (!target.closest('[data-post-composer], input, textarea')) event.preventDefault();
  }, true));
}

async function openComposer(page: Page) {
  await page.goto('/#posts');
  const composer = page.getByRole('form', { name: 'Create a post' });
  const field = composer.getByRole('textbox', { name: 'Your post' });
  await field.click();
  await expect(field).toBeFocused();
  await expect(composer).toHaveAttribute('data-expanded', 'true');
  return { composer, field };
}

const focusedInComposer = (page: Page) => page.evaluate(() => !!document.activeElement?.closest('[data-post-composer]'));

for (const safari of [false, true]) {
  test(`a press outside blurs and collapses the composer, keeping the draft${safari ? ' (Safari focus)' : ''}`, async ({ page }) => {
    const { composer, field } = await openComposer(page);
    if (safari) await emulateSafariFocus(page);
    await field.pressSequentially('A draft that stays');
    const collapsedHeight = 50;
    // Text of a post in the feed: not focusable, so only the composer can end the focus.
    await page.locator('#main-content article.post-card').first().locator('p').first().click();
    await expect(field).not.toBeFocused();
    await expect(composer).not.toHaveAttribute('data-expanded', 'true');
    await expect.poll(async () => Math.round((await field.boundingBox())!.height)).toBe(collapsedHeight);
    await expect(field).toHaveValue('A draft that stays');
    // Back in: it opens again with the draft.
    await field.click();
    await expect(composer).toHaveAttribute('data-expanded', 'true');
    await expect(field).toHaveValue('A draft that stays');
  });

  test(`the composer's own controls keep it open${safari ? ' (Safari focus)' : ''}`, async ({ page }) => {
    const { composer, field } = await openComposer(page);
    if (safari) await emulateSafariFocus(page);
    if (await isRefined(page)) {
      // Its buttons and sheets never close the box or take the text away; the cursor returns.
      await chooseAudience(composer, 'Close friends');
      await expect(composer).toHaveAttribute('data-expanded', 'true');
      const places = await openPlaces(composer);
      await expect(composer).toHaveAttribute('data-expanded', 'true');
      await places.getByRole('button', { name: 'Close', exact: true }).click();
      const files = page.waitForEvent('filechooser');
      await openPostAttachmentChooser(composer);
      await files;
      await expect(composer).toHaveAttribute('data-expanded', 'true');
      await field.click();
      const sheet = await openPlaces(composer);
      await page.mouse.click(2, 2);
      await expect(sheet).toHaveCount(0);
      return;
    }
    const audience = composer.getByRole('button', { name: /^Audience:/ });
    await audience.click();
    await expect(composer.locator('.composer-audience')).toHaveAttribute('aria-expanded', 'true');
    await expect(composer).toHaveAttribute('data-expanded', 'true');
    await composer.getByRole('button', { name: 'Close friends', exact: true }).click();
    await expect(composer.getByRole('button', { name: 'Audience: Close friends' })).toBeVisible();
    await expect(composer).toHaveAttribute('data-expanded', 'true');
    const location = composer.getByRole('button', { name: 'Add location' });
    await location.click();
    await expect(location).toHaveAttribute('aria-expanded', 'true');
    await expect(composer).toHaveAttribute('data-expanded', 'true');
    await composer.getByRole('button', { name: 'Done' }).click();
    const chooser = page.waitForEvent('filechooser');
    await openPostAttachmentChooser(composer);
    await chooser;
    await expect(composer).toHaveAttribute('data-expanded', 'true');
    // Back to writing, then out: the open picker closes with it.
    await field.click();
    await audience.click();
    await expect(composer.getByRole('dialog', { name: 'Choose audience' })).toBeVisible();
    const sheet = composer.getByRole('dialog', { name: 'Choose audience' });
    await page.mouse.click(2, 2);
    await expect(sheet).toHaveCount(0);
    await expect(composer).not.toHaveAttribute('data-expanded', 'true');
  });
}

test('scrolling the composer out of view blurs and collapses it, keeping the draft', async ({ page }) => {
  const { composer, field } = await openComposer(page);
  await field.pressSequentially('Scrolled away');
  const box = (await page.locator('#main-content').boundingBox())!;
  await page.mouse.move(box.x + box.width / 2, Math.min(box.y + box.height, 844) - 120);
  await page.mouse.wheel(0, 1600);
  await expect.poll(async () => (await composer.boundingBox())!.y + (await composer.boundingBox())!.height).toBeLessThan(0);
  await expect.poll(() => focusedInComposer(page)).toBe(false);
  await expect(composer).not.toHaveAttribute('data-expanded', 'true');
  await expect(field).toHaveValue('Scrolled away');
});

test('scrolling just the text field above the viewport releases focus before the toolbar leaves', async ({ page }) => {
  const { composer, field } = await openComposer(page);
  await field.fill('Keep this draft');
  await field.evaluate((input) => {
    window.scrollBy({ top: input.getBoundingClientRect().bottom + 2, behavior: 'instant' });
  });
  await expect(field).not.toBeFocused();
  await expect(composer).toBeInViewport();
  await expect(field).toHaveValue('Keep this draft');
});
