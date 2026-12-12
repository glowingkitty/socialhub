import { beginScrollGesture, endScrollGesture } from '../scroll-gesture';
import { expect, test, type Locator, type Page } from '@playwright/test';
import { mockPlaces } from '../contact-helpers';

async function widthMatches(card: Locator, container: Locator) {
  const cardBox = (await card.boundingBox())!;
  const containerBox = (await container.boundingBox())!;
  expect(cardBox.x).toBeCloseTo(containerBox.x, 0);
  expect(cardBox.width).toBeCloseTo(containerBox.width, 0);
}

async function wheel(page: Page, surface: Locator, delta: number) {
  const box = (await surface.boundingBox())!;
  await page.mouse.move(box.x + box.width / 2, Math.max(170, Math.min(page.viewportSize()!.height - 150, box.y + 160)));
  await page.mouse.wheel(0, delta);
}

test('posts use the ordinary page width and the floating control collapses while scrolling down', async ({ page }) => {
  await page.goto('/#posts');
  const main = page.locator('#main-content');
  const content = main.locator('.posts-view-content');
  await widthMatches(main.locator('.post-card').first(), content.locator('.posts-view-transition'));
  const [bounds, mainBounds] = await Promise.all([content.boundingBox(), main.boundingBox()]);
  expect((bounds!.x - mainBounds!.x) * 2 + bounds!.width).toBeCloseTo(mainBounds!.width, 0);
  if (page.viewportSize()!.width < 768) expect(bounds!.width).toBe(page.viewportSize()!.width - 28);

  const filter = page.getByRole('button', { name: 'Search and filter' });
  const options = page.getByRole('button', { name: 'Show controls' });
  const shell = page.locator('.app-shell');
  const addButton = page.getByRole('button', { name: 'Create post' });
  const nav = await page.getByRole('navigation', { name: 'Main navigation' }).boundingBox();
  const add = await addButton.boundingBox();
  const filterBox = (await filter.boundingBox())!;
  const wide = page.viewportSize()!.width >= 900;
  if (wide) expect(filterBox.y + filterBox.height / 2).toBe(nav!.y + nav!.height / 2);
  else expect(filterBox.y + filterBox.height).toBeLessThan(nav!.y);
  expect(filterBox.x + filterBox.width).toBeLessThan(add!.x);
  if (page.viewportSize()!.width < 768) {
    expect(filterBox.x).toBeLessThan(bounds!.x);
    expect(filterBox.x + filterBox.width).toBeGreaterThan(bounds!.x);
    expect(await page.evaluate(({x,y}) => document.elementsFromPoint(x + 35, y + 24)
      .some(element => element.closest('.posts-view-content')), filterBox)).toBe(true);
  }

  await wheel(page, content, 5);
  await expect.poll(() => page.evaluate(() => scrollY)).toBeGreaterThan(0);
  await expect(options).toHaveCount(0);
  await beginScrollGesture(page, 290);
  await expect(options).toBeVisible();
  await expect(filter).toHaveCount(0);
  await expect(page.getByRole('button', { name: 'Show map' })).toHaveCount(0);
  await expect(page.getByRole('button', { name: 'Show grid' })).toHaveCount(0);
  await expect(shell).toHaveAttribute('data-chrome-hidden', 'true');
  await expect(page.getByRole('navigation', { name: 'Main navigation' })).toHaveCount(0);
  await expect(shell.locator('.app-header')).toHaveCSS('opacity', '0');
  if (wide) expect((await addButton.boundingBox())!.y).toBe(add!.y);
  else await expect.poll(async () => (await addButton.boundingBox())!.y).toBeGreaterThan(add!.y + 48);

  await page.evaluate(() => window.scrollBy(0, -85));
  await expect(options).toBeVisible();
  await expect(shell).toHaveAttribute('data-chrome-hidden', 'true');

  await options.click();
  await endScrollGesture(page);
  await expect(filter).toBeVisible();
  await expect(page.getByRole('button', { name: 'Show grid' })).toBeVisible();
  await expect(page.getByRole('navigation', { name: 'Main navigation' })).toBeVisible();
  await expect(shell.locator('.app-header')).toHaveCSS('opacity', '1');
  await expect.poll(async () => (await addButton.boundingBox())!.y).toBeCloseTo(add!.y, 0);
  // A finished wheel gesture restores the controls with the page still scrolled.
  await wheel(page, content, -150);
  await expect.poll(() => page.evaluate(() => scrollY)).toBeLessThan(150);
  await expect(filter).toBeVisible();
  await expect(options).toHaveCount(0);
  await beginScrollGesture(page, 290);
  await expect(options).toBeVisible();
  await addButton.click();
  await endScrollGesture(page);
  const composer = page.getByRole('form', { name: 'Create a post' });
  await expect(composer.getByRole('textbox', { name: 'Your post' })).toBeFocused();
  await expect(shell).not.toHaveAttribute('data-chrome-hidden');
  await composer.getByRole('textbox', { name: 'Your post' }).fill('A new post');
  await expect(shell).not.toHaveAttribute('data-chrome-hidden');
});

test('profile controls track only the profile scroller and respect the Posts reading width', async ({ page }) => {
  await mockPlaces(page);
  await page.goto('/?panel=profile:lena#people');
  const pane = page.getByRole('region', { name: 'Profile details' });
  const postControls = pane.getByRole('group', { name: 'Profile post views' });
  const grid = pane.locator('.post-grid');
  // The tab body (the page-content that holds the tab bar); the Block · Report row above it is a
  // sibling page-content since b47fa766.
  const tabBody = pane.locator('.page-content').filter({ has: page.getByRole('tablist', { name: 'Profile sections' }) });
  await widthMatches(grid, tabBody);
  await postControls.getByRole('button', { name: 'Show list' }).click();
  const feed = pane.getByRole('region', { name: 'Profile posts' });
  const tabBox = (await tabBody.boundingBox())!;
  const feedBox = (await feed.boundingBox())!;
  expect(feedBox.width).toBeCloseTo(Math.min(tabBox.width, 720), 0);
  expect(feedBox.x + feedBox.width / 2).toBeCloseTo(tabBox.x + tabBox.width / 2, 0);
  await widthMatches(pane.locator('.post-card').first(), feed);
  const scroller = page.locator('#context-pane');
  await beginScrollGesture(page, 380, scroller);
  const options = postControls.getByRole('button', { name: 'Show controls' });
  await expect(options).toBeVisible();
  if (page.viewportSize()!.width >= 900) {
    await expect(page.getByRole('navigation', { name: 'Main navigation' })).toBeVisible();
    await expect(page.locator('.app-shell')).not.toHaveAttribute('data-chrome-hidden');
    await expect(page.locator('.app-shell > .options-fab')).toHaveAttribute('inert', '');
    const mainMap = await page.locator('.app-shell > .map-fab').boundingBox();
    const paneBox = await pane.boundingBox();
    expect(mainMap!.x + mainMap!.width).toBeLessThan(paneBox!.x);
  }
  await options.click();
  await endScrollGesture(page);
  await expect(postControls.getByRole('button', { name: 'Show map' })).toBeVisible();

  await pane.getByRole('tab', { name: 'Events', exact: true }).click();
  const eventControls = pane.getByRole('group', { name: 'Profile event views' });
  await widthMatches(pane.getByRole('region', { name: 'Profile events' }), tabBody);
  await beginScrollGesture(page, 410, scroller);
  await expect(eventControls.getByRole('button', { name: 'Show controls' })).toBeVisible();
  await eventControls.getByRole('button', { name: 'Show controls' }).click();
  await endScrollGesture(page);
  await expect(eventControls.getByRole('button', { name: 'Search and filter' })).toBeVisible();
});

test('the detail breadcrumb hides with the top bars and returns at scroll end', async ({ page }, info) => {
  test.skip(info.project.name !== 'phone', 'The desktop split keeps its shared bars.');
  await page.goto('/?panel=event:crafting#events');
  const pane = page.getByRole('region', { name: 'Event details' });
  const crumb = pane.getByRole('button', { name: 'Back to Events', exact: true });
  await expect(crumb).toBeVisible();
  // Phones keep the back button at the very top (the ••• menu is gone on detail screens).
  expect((await crumb.boundingBox())!.y).toBeLessThan(40);
  const scroller = page.locator('#context-pane');
  await beginScrollGesture(page, 360, scroller);
  await expect(page.locator('.app-shell')).toHaveAttribute('data-chrome-hidden', 'true');
  // Owner request 29 Nov 2026: it leaves with the top bars instead of covering the content.
  await expect(crumb).toHaveCSS('opacity', '0');
  await endScrollGesture(page);
  await expect(page.locator('.app-shell')).not.toHaveAttribute('data-chrome-hidden');
  expect(await scroller.evaluate(element => element.scrollTop)).toBeGreaterThan(1);
  await expect(crumb).toHaveCSS('opacity', '1');
  await crumb.click();
  await expect(pane).toHaveCount(0);
  await expect(page.getByRole('navigation', { name: 'Main navigation' })).toBeVisible();
});
