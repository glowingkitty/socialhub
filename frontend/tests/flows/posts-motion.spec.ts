import { test, expect, type Page } from '../motion';
import { mockPlaces, stored } from '../contact-helpers';

// Posts: like pop/burst/count roll, smooth comment expand/collapse, and post location
// precision (city/country centres, an exact spot, or none). OSM services are mocked.

const firstPost = (page: Page) => page.locator('.post-entry').first();
const animations = (page: Page, selector: string) =>
  page.evaluate((selector) => {
    const element = document.querySelector(selector);
    // Script-driven animations only (the colour change is a plain CSS transition).
    return element
      ? element
          .getAnimations()
          .filter((animation) => !(animation instanceof CSSTransition))
          .map((animation) => (animation.effect as KeyframeEffect).getKeyframes().map((frame) => ({ transform: frame.transform, opacity: frame.opacity })))
      : null;
  }, selector);

test('like: red filled heart with a pop and a ring; the count rolls; unlike has no burst', { tag: '@motion' }, async ({ page }) => {
  await page.goto('/#posts');
  const post = firstPost(page);
  const like = post.getByRole('button', { name: 'Like post' });
  await expect(like).toBeVisible();
  const before = Number(await post.locator('.like-count').textContent());
  await expect(post.locator('.heart')).toHaveCSS('fill', 'none');
  await like.click();
  const unlike = post.getByRole('button', { name: 'Unlike post' });
  await expect(unlike).toHaveAttribute('aria-pressed', 'true');
  const id = await post.getAttribute('data-post-id');
  const heart = await animations(page, `[data-post-id="${id}"] .heart`);
  expect(heart?.[0]?.map((frame) => frame.transform)).toEqual(['scale(1)', 'scale(1.3)', 'scale(0.94)', 'scale(1)']);
  const ring = await animations(page, `[data-post-id="${id}"] .like-burst`);
  expect(ring?.[0]?.[0]).toMatchObject({ transform: 'scale(0.35)' });
  expect(await animations(page, `[data-post-id="${id}"] .like-count`)).toHaveLength(1);
  await expect(post.locator('.like-count')).toHaveText(String(before + 1));
  await expect(post.locator('.heart')).toHaveCSS('fill', 'rgb(224, 36, 94)');
  await page.waitForTimeout(500);
  // Unlike: back to the outline, the heart shrinks a little and settles (like-motion.ts since
  // e735fa8d), the count rolls back down, no burst.
  await unlike.click();
  await expect(post.getByRole('button', { name: 'Like post' })).toHaveAttribute('aria-pressed', 'false');
  expect(await animations(page, `[data-post-id="${id}"] .like-burst`)).toEqual([]);
  const unliked = await animations(page, `[data-post-id="${id}"] .heart`);
  expect(unliked).toHaveLength(1);
  expect(unliked![0].map((frame) => frame.transform)).toEqual(['scale(1)', 'scale(0.8)', 'scale(1)']);
  const countBack = await animations(page, `[data-post-id="${id}"] .like-count`);
  expect(countBack).toHaveLength(1);
  expect(countBack![0][0]).toMatchObject({ transform: 'translateY(-7px)', opacity: '0' });
  await expect(post.locator('.like-count')).toHaveText(String(before));
  await expect(post.locator('.heart')).toHaveCSS('fill', 'none');
  const saved = (await stored(page)).posts.find((item: { id: string }) => item.id === id);
  expect(saved.liked).toBe(false);
});

test.describe('reduced motion', () => {
  test.use({ reducedMotion: 'reduce' });
  test('like only changes colour', async ({ page }) => {
    await page.goto('/#posts');
    const post = firstPost(page);
    const id = await post.getAttribute('data-post-id');
    await post.getByRole('button', { name: 'Like post' }).click();
    await expect(post.locator('.heart')).toHaveCSS('fill', 'rgb(224, 36, 94)');
    expect(await page.evaluate((id) => document.querySelector(`[data-post-id="${id}"]`)!.getAnimations({ subtree: true }).filter((animation) => !(animation instanceof CSSTransition)).length, id)).toBe(0);
  });
});

test('comments expand and collapse smoothly with ease-in-out', { tag: '@motion' }, async ({ page }) => {
  await mockPlaces(page);
  await page.goto('/#posts');
  const post = firstPost(page);
  // Sample the height from the click on: it grows without jumps, then the comments are fully open.
  const id = await post.getAttribute('data-post-id');
  await page.evaluate((id) => {
    const values: number[] = [];
    // Starts on the click itself (the post may first be scrolled into view).
    (window as unknown as { __heights: Promise<number[]> }).__heights = new Promise((resolve) => {
      document.addEventListener('click', () => {
        const start = performance.now();
        const frame = () => {
          values.push(document.querySelector(`[data-post-id="${id}"] .comments-reveal`)?.getBoundingClientRect().height ?? 0);
          if (performance.now() - start < 600) requestAnimationFrame(frame);
          else resolve(values);
        };
        requestAnimationFrame(frame);
      }, { once: true, capture: true });
    });
  }, id);
  await post.locator('[data-post-action="comments"]').click();
  const heights = await page.evaluate(() => (window as unknown as { __heights: Promise<number[]> }).__heights);
  const reveal = post.locator('.comments-reveal');
  const final = heights.at(-1)!;
  expect(final).toBeGreaterThan(40);
  expect(heights.some((height) => height > 2 && height < final - 2), `passes through in-between heights: ${heights.join(',')}`).toBe(true);
  for (let index = 1; index < heights.length; index++) expect(heights[index]).toBeGreaterThanOrEqual(heights[index - 1] - 0.5);
  await expect(post.getByRole('region', { name: 'Comments' })).toBeVisible();
  // Collapse: shrinks, then unmounts.
  await post.locator('[data-post-action="comments"]').click();
  await expect.poll(() => reveal.evaluate((element) => element.getBoundingClientRect().height).catch(() => 0)).toBeLessThan(final - 2);
  await expect(post.getByRole('region', { name: 'Comments' })).toHaveCount(0);
});

test('post location: city and country centres, an exact spot, or none', { tag: '@motion' }, async ({ page, context }) => {
  await mockPlaces(page);
  await context.grantPermissions(['geolocation']);
  await context.setGeolocation({ latitude: 52.513247, longitude: 13.453712, accuracy: 10 });
  const compose = async (text: string, choice?: RegExp | 'venue') => {
    await page.getByRole('button', { name: 'Create post' }).click();
    const dialog = page.locator('#main-content').getByRole('form', { name: 'Create a post' });
    await dialog.getByRole('textbox').first().fill(text);
    if (choice) {
      await dialog.getByRole('button', { name: 'Add location' }).click();
      const picker = dialog.getByRole('dialog', { name: 'Choose location' });
      // A nearby venue from the shared place picker (mocked Overpass), or only the city/country.
      if (choice === 'venue') await picker.getByRole('radiogroup', { name: 'Nearby places' }).getByRole('radio', { name: /xHain Hack & Makespace/ }).click();
      else await picker.getByRole('button', { name: choice }).click();
    }
    await dialog.getByRole('button', { name: 'Post', exact: true }).click();
    await expect(page.locator("[data-pinned-post]")).toContainText(text);
    await expect(page.locator("[data-pinned-post]")).toHaveCSS('animation-name', 'own-post-enter');
  };
  await page.goto('/#posts');
  await compose('City post', /Just the city · Berlin/);
  await compose('Country post', /Country · Germany/);
  await compose('Exact post', 'venue');
  await compose('No place post');
  const posts = (await stored(page)).posts as { text: string; location?: unknown }[];
  const location = (text: string) => posts.find((post) => post.text === text)?.location;
  // City/country: the place centre, never the device position.
  expect(location('City post')).toEqual({ precision: 'city', label: 'Berlin', latitude: 52.52, longitude: 13.405 });
  expect(location('Country post')).toEqual({ precision: 'country', label: 'Germany', latitude: 51.1657, longitude: 10.4515 });
  // xHain is also a space in the demo: the picker lists it once, as the space, and the post keeps
  // the space's position rather than the map node's (e9475981, as in posts-place.spec.ts).
  expect(location('Exact post')).toEqual({ precision: 'exact', label: 'xHain Hack & Makespace', latitude: 52.5132, longitude: 13.4537 });
  expect(location('No place post')).toBeUndefined();
  // The labels show on the own profile.
  await page.goto('/profile/own/posts/' + (posts as {id?: string; text: string}[]).find((post) => post.text === 'No place post')!.id);
  const card = (text: string) => page.locator('.post-entry').filter({ hasText: text });
  await expect(card('City post').locator('.post-location')).toHaveText('Berlin');
  await expect(card('Country post').locator('.post-location')).toHaveText('Germany (country)');
  await expect(card('Exact post').locator('.post-location')).toHaveText('xHain Hack & Makespace');
  await expect(card('No place post').locator('.post-location')).toHaveCount(0);
});

test('posts map: pins at the stored precision; tapping opens the post; same-spot posts open together', async ({ page }) => {
  await mockPlaces(page);
  await page.goto('/#posts');
  await page.getByRole('button', { name: 'Search and filter' }).click();
  await page.getByRole('textbox', { name: 'Search posts' }).fill('A table full of half-finished ideas');
  await page.getByRole('button', { name: 'Show results' }).click();
  await page.getByRole('button', { name: 'Show map' }).click();
  const map = page.getByRole('region', { name: 'Map of posts' });
  await expect(map).toBeVisible();
  // No title container over the map.
  await expect(page.getByRole('heading', { name: /Posts around/ })).toHaveCount(0);
  // The full map covers the list (its cards hide once the reveal has covered them).
  await expect(page.locator('.post-entry').first()).toBeHidden();
  // With the matching post isolated, the xHain pin opens that exact-spot post.
  await map.getByRole('button', { name: /Marco: A table full/ }).click();
  const dialog = page.getByRole('dialog', { name: 'Post' });
  await expect(dialog.locator('.post-card')).toHaveCount(1);
  await expect(dialog.getByText(/A table full of half-finished ideas/)).toBeVisible();
  await dialog.getByRole('button', { name: 'Close post' }).click();
  await expect(dialog).toHaveCount(0);
  // Two posts at Berlin's centre never split apart: tapping them lists them together.
  await page.getByRole('button', { name: 'Hide map' }).click();
  await page.evaluate(async () => {
    const modulePath = '/src/lib/demo.ts';
    const { demo, saveDemo } = await import(modulePath) as typeof import('../../src/lib/demo');
    for (const word of ['one', 'two']) {
      demo.posts.push({
        id: 'crossing-' + word, text: 'Zebra crossing chat ' + word,
        authorId: 'marco', audience: 'public', time: 'Just now', likes: 0, liked: false, comments: [],
        location: { precision: 'city', label: 'Berlin', latitude: 52.52, longitude: 13.405 },
      });
    }
    saveDemo();
  });
  await page.reload();
  await page.getByRole('button', { name: 'Search and filter' }).click();
  await page.getByRole('textbox', { name: 'Search posts' }).fill('Zebra crossing');
  await page.getByRole('button', { name: 'Show results' }).click();
  await expect(page.locator('.post-entry').filter({ hasText: 'Zebra crossing chat' })).toHaveCount(2);
  await page.getByRole('button', { name: 'Show map' }).click();
  await map.getByRole('button', { name: /2 posts here\. Zoom in/ }).dispatchEvent('click');
  const many = page.getByRole('dialog', { name: '2 posts from Berlin' });
  await expect(many).toBeVisible();
  await expect(many.locator('.post-card')).toHaveCount(2);
});
