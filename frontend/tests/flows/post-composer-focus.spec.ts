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

// Owner bug, build 14: after choosing in a picker the field showed only its first line until it
// was tapped again. With text it shows all of it, focused or not, never scrolls inside, and a
// picker opened while writing gives the focus back when it closes.
test('a long draft stays whole through the pickers and the focus returns to it', async ({ page }) => {
  const { composer, field } = await openComposer(page);
  const lines = Array.from({ length: 8 }, (_, i) => `The motorized ballpit, line ${i + 1}`).join('\n');
  await field.fill(lines);
  const whole = async () => field.evaluate((element) => element.scrollHeight <= element.clientHeight + 1);
  await expect.poll(whole).toBe(true);
  const height = (await field.boundingBox())!.height;
  expect(height).toBeGreaterThan(8 * 20);
  const kept = async () => {
    await expect.poll(async () => (await field.boundingBox())!.height).toBeGreaterThanOrEqual(height - 1);
    expect(await whole()).toBe(true);
    await expect(field).toHaveValue(lines);
  };
  // Audience: choose, the picker closes, the focus is back.
  await composer.getByRole('button', { name: /^Audience:/ }).click();
  await kept();
  await composer.getByRole('button', { name: 'Close friends', exact: true }).click();
  await kept();
  await expect(field).toBeFocused();
  // Place: open and close.
  await composer.getByRole('button', { name: 'Add location' }).click();
  await kept();
  await composer.getByRole('button', { name: 'Done' }).click();
  await kept();
  await expect(field).toBeFocused();
  // Focus elsewhere entirely: still whole.
  await page.locator('#main-content article.post-card').first().locator('p').first().click();
  await expect(field).not.toBeFocused();
  await kept();
});

// Owner, 23 Dec 2026: on a phone the menu, share and profile buttons covered the first line while writing.
test('nothing floats over the text while writing, and the controls come back', async ({ page }) => {
  await page.goto('/#posts');
  const form = page.getByRole('form', { name: 'Create a post' });
  const text = form.getByRole('textbox', { name: 'Your post' });
  // On both sizes; the menu button itself exists only on phones.
  const profile = page.locator('.app-header .my-profile');
  await expect(profile).toBeVisible();
  await text.click();
  await text.pressSequentially('A first line that has to stay readable.');
  await text.press('End');
  await text.fill(Array.from({ length: 30 }, (_, i) => `line ${i}`).join('\n'));
  // Any button floating over the page must not sit on the field, wherever the page is scrolled.
  const covering = () => text.evaluate((field) => {
    const a = field.getBoundingClientRect();
    return Array.from(document.querySelectorAll<HTMLElement>('.app-header button, .app-header a, .app-shell > button'))
      .filter((element) => {
        const b = element.getBoundingClientRect();
        return getComputedStyle(element).visibility !== 'hidden' && b.width > 0 && b.height > 0
          && b.left < a.right && b.right > a.left && b.top < a.bottom && b.bottom > a.top;
      }).map((element) => element.getAttribute('aria-label') ?? element.className);
  });
  const scrollTo = (top: number) => form.evaluate((element, y) => {
    let scroller = element.parentElement;
    while (scroller && !(scroller.scrollHeight > scroller.clientHeight + 1 && /auto|scroll/.test(getComputedStyle(scroller).overflowY))) scroller = scroller.parentElement;
    (scroller ?? document.scrollingElement)!.scrollTop = y;
  }, top);
  for (const top of [0, 60, 160]) {
    await scrollTo(top);
    await expect.poll(covering).toEqual([]);
  }
  await scrollTo(0);
  await text.fill('');
  await text.blur();
  await expect(profile).toBeVisible();
});

test('focus moved to another control right after a picker closes stays there', async ({ page }) => {
  await page.addInitScript(() => {
    navigator.geolocation.getCurrentPosition = (_success, failure) => failure?.({
      code: 1, message: 'Permission denied', PERMISSION_DENIED: 1, POSITION_UNAVAILABLE: 2, TIMEOUT: 3,
    });
  });
  const { composer, field } = await openComposer(page);
  await field.pressSequentially('Hello');
  await composer.getByRole('button', { name: 'Add location' }).press('Enter');
  const city = composer.getByRole('button', { name: /^Just the city/ });
  await expect(city).toBeVisible();
  // Close the picker and focus the new button before the next frame, as a fast keyboard user can.
  await city.evaluate((button) => {
    (button as HTMLElement).click();
    return new Promise<void>((resolve) => queueMicrotask(() => {
      document.querySelector<HTMLElement>('[data-post-composer] button[aria-label^="Remove location"]')?.focus();
      resolve();
    }));
  });
  const remove = composer.getByRole('button', { name: /^Remove location/ });
  await expect(remove).toBeFocused();
  await page.evaluate(() => new Promise((resolve) => requestAnimationFrame(() => requestAnimationFrame(resolve))));
  await expect(remove).toBeFocused();
  await page.keyboard.press('Enter');
  await expect(remove).toHaveCount(0);
});
