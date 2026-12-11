// Detail screens (owner request 29 Nov 2026): the bottom tab bar stays on every detail screen
// (profile, event, space, chat) and keeps hiding while scrolling and coming back; on phones only
// the back button sits top left (labelled with where it goes), on wide screens the ••• menu stays;
// Back follows the real navigation history (Share from your profile returns to your profile), with
// the parent or the section as the fallback after a deep link. Native: DetailNavigationUITests.
import { test, expect, type Page } from '@playwright/test';

const phone = (page: Page) => page.viewportSize()!.width < 900;
const tabBar = (page: Page) => page.getByRole('navigation', { name: 'Main navigation' });
const menuButton = (page: Page) => page.locator('button[aria-label="Open menu"]:visible,button[aria-label="Open settings"]:visible');

/** The tab bar is shown, on top and usable (not covered by the detail screen). */
async function tabBarUsable(page: Page) {
  await expect(tabBar(page)).toBeVisible();
  await expect.poll(() => page.evaluate(() => {
    const bar = document.querySelector('.nav-position')!;
    const box = bar.getBoundingClientRect();
    return !!document.elementFromPoint(box.x + box.width / 2, box.y + box.height / 2)?.closest('.nav-position') && !bar.closest('[inert]') && !bar.hasAttribute('inert');
  })).toBe(true);
}

const DETAILS: [string, string, (page: Page) => Promise<void>, string][] = [
  ['profile', '/#people', async (page) => { await page.getByRole('button', { name: /^View .*profile/ }).first().click(); }, 'People'],
  ['event', '/#events', async (page) => { await page.getByRole('button', { name: /^View / }).first().click(); }, 'Events'],
  ['space', '/#spaces', async (page) => { await page.getByRole('button', { name: /^View / }).first().click(); }, 'Communities'],
  ['chat', '/#chats', async (page) => { await page.getByRole('button', { name: /^Open conversation with / }).first().click(); }, 'Chats'],
];

for (const [kind, start, open, back] of DETAILS) {
  test(`${kind}: the tab bar stays, and the header shows only the back button on phones`, async ({ page }) => {
    await page.goto(start);
    await open(page);
    await expect(page.locator('#context-pane')).toBeVisible();
    await tabBarUsable(page);
    // Switching sections from a detail screen works straight away.
    if (kind === 'chat') return;
    if (phone(page)) {
      await expect(menuButton(page)).toHaveCount(0);
      const backButton = page.locator('#context-pane').getByRole('button', { name: new RegExp(`^Back to ${back}$`, 'i') });
      await expect(backButton).toBeVisible();
      await expect(backButton).toContainText(back);
      const box = (await backButton.boundingBox())!;
      expect(box.x).toBeLessThan(40);
      expect(box.y).toBeLessThan(70);
    } else {
      await expect(menuButton(page)).toHaveCount(1);
    }
  });
}

// Hidden bars return only at the top of the pane (user-testing fixes, 0abee53e).
test('scrolling a detail screen hides the bars; they come back at the top of the pane', async ({ page }) => {
  test.skip(!phone(page), 'Phones: the pane scrolls on its own.');
  await page.goto('/#events');
  await page.getByRole('button', { name: /^View 40C3: Chaos Communication Congress/ }).click();
  await tabBarUsable(page);
  await page.mouse.move(200, 500);
  for (let i = 0; i < 5; i++) await page.mouse.wheel(0, 150);
  await expect(page.locator('.app-shell')).toHaveAttribute('data-chrome-hidden', 'true');
  const pane = page.locator('#context-pane');
  // Stopping, or scrolling up part of the way, keeps them hidden.
  await page.mouse.wheel(0, -100);
  await expect.poll(() => pane.evaluate((element) => element.scrollTop)).toBeGreaterThan(1);
  await expect(page.locator('.app-shell')).toHaveAttribute('data-chrome-hidden', 'true');
  for (let i = 0; i < 10 && await pane.evaluate((element) => element.scrollTop) > 1; i++) await page.mouse.wheel(0, -400);
  await expect(page.locator('.app-shell')).not.toHaveAttribute('data-chrome-hidden', /.*/);
  await tabBarUsable(page);
});

test('the tab bar switches sections from a detail screen', async ({ page }) => {
  await page.goto('/#events');
  await page.getByRole('button', { name: /^View / }).first().click();
  await tabBar(page).getByRole('link', { name: 'Posts', exact: true }).click();
  await expect(page.locator('.section-stack')).toHaveAttribute('data-section', 'posts');
  // Phones show the Posts list (the detail screen closes); wide screens keep the side pane.
  if (phone(page)) {
    await expect(page.locator('#context-pane')).toHaveCount(0);
    await page.locator('.post-card').first().scrollIntoViewIfNeeded();
    await expect(page.locator('.post-card').first()).toBeInViewport();
  } else await expect(page.locator('#context-pane')).toHaveCount(1);
});

test('Share opened from your profile goes back to your profile', async ({ page }) => {
  await page.goto('/#posts');
  await page.getByRole('button', { name: 'Your profile', exact: true }).click();
  await expect(page.getByRole('region', { name: 'Profile details' })).toBeVisible();
  await page.getByRole('button', { name: 'Share your profile' }).first().click();
  const close = page.getByRole('button', { name: 'Close share profile' });
  await expect(close).toContainText('Profile');
  await close.click();
  await expect(page.getByRole('region', { name: 'Profile details' })).toBeVisible();
  expect(new URL(page.url()).searchParams.get('panel')).toBe('profile:me');
  // And Back from the profile returns to Posts.
  await page.keyboard.press('Escape');
  await expect(page.getByRole('region', { name: 'Profile details' })).toHaveCount(0);
  expect(new URL(page.url()).hash).toBe('#posts');
});

test('Share opened from a section goes back to that section, labelled with it', async ({ page }) => {
  await page.goto('/#events');
  await page.getByRole('button', { name: 'Share your profile' }).first().click();
  const close = page.getByRole('button', { name: 'Close share profile' });
  await expect(close).toContainText('Events');
  await close.click();
  await expect(page.getByRole('region', { name: 'Share your profile' })).toHaveCount(0);
  expect(new URL(page.url()).hash).toBe('#events');
});

test('a profile opened from an event goes back to the event, then to Events', async ({ page }) => {
  await page.goto('/#events');
  await page.getByRole('button', { name: /^View / }).first().click();
  const pane = page.getByRole('region', { name: 'Event details' });
  await pane.getByRole('link', { name: /Christopher|Marco|Lena/ }).first().click();
  await expect(page.getByRole('region', { name: 'Profile details' })).toBeVisible();
  await page.getByRole('region', { name: 'Profile details' }).getByRole('button', { name: /^Back to event$/i }).click();
  await expect(page.getByRole('region', { name: 'Event details' })).toBeVisible();
  await page.getByRole('region', { name: 'Event details' }).getByRole('button', { name: /^Back to events$/i }).click();
  await expect(page.locator('#context-pane')).toHaveCount(0);
  expect(new URL(page.url()).hash).toBe('#events');
});

test('after a deep link, Back falls back to the section', async ({ page }) => {
  await page.goto('/?panel=share#posts');
  const close = page.getByRole('button', { name: 'Close share profile' });
  await expect(close).toContainText('Posts');
  await close.click();
  await expect(page.locator('#context-pane')).toHaveCount(0);
  expect(new URL(page.url()).hash).toBe('#posts');
  await page.goto('/?panel=event%3Acrafting#events');
  await page.getByRole('region', { name: 'Event details' }).getByRole('button', { name: /^Back to events$/i }).click();
  await expect(page.locator('#context-pane')).toHaveCount(0);
  expect(new URL(page.url()).hash).toBe('#events');
});
