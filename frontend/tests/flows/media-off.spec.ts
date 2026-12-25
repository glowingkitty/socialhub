import { test, expect, type Locator, type Page } from '@playwright/test';
import { healthy, revealPost } from '../helpers';
import { DEMO_MEDIA_SHIPPED, removedMediaPrefixes } from '../media';
import { inNewLook } from '../refined';

// Media-off demo mode (src/lib/media.ts, docs/specs/media-placeholders.md): with `?media=none`
// no file from the removable media folders is requested, and code-drawn placeholders keep every
// frame. The runtime override works against any build, so this spec runs in both suite modes.

const prefixes = removedMediaPrefixes();

/** Records same-origin requests to removable media folders (docs/reports/media-remove.txt). */
function watchRequests(page: Page) {
  const hits: string[] = [];
  page.on('request', (request) => {
    const url = new URL(request.url());
    const local = url.hostname === '127.0.0.1' || url.hostname === 'localhost';
    if (local && prefixes.some((prefix) => url.pathname.startsWith(prefix))) hits.push(url.pathname);
  });
  return hits;
}

const decode = (src: string) => decodeURIComponent(src.replace(/^data:image\/svg\+xml;charset=utf-8,/, ''));
async function placeholderKinds(root: Page | Locator) {
  const sources = await root.locator('img[src^="data:image/svg+xml"]').evaluateAll((images) => images.map((image) => image.getAttribute('src')!));
  return new Set(sources.map((src) => decode(src).match(/data-placeholder="(\w+)"/)?.[1]).filter(Boolean));
}

test('the manifest names the removable media folders', () => {
  expect(prefixes).toEqual(expect.arrayContaining(['/images/', '/media/', '/stickers/', '/proof/']));
});

test('main screens request no removable media and show placeholders', async ({ page }) => {
  test.setTimeout(60_000);
  const hits = watchRequests(page);
  await page.goto('/?media=none#people');
  await expect(page.locator('html')).toHaveAttribute('data-media', 'none');
  await expect(page.getByRole('button', { name: "View Marco's profile", exact: true }).first()).toBeVisible();
  await page.getByRole('button', { name: 'Show map' }).click();
  const mapPortrait = page.locator('.people-map-pin img, .people-map-cluster img').first();
  await expect(mapPortrait).toHaveAttribute('src', /^data:image\/svg\+xml/);
  expect(decode((await mapPortrait.getAttribute('src'))!)).toContain('data-placeholder="avatar"');
  await page.getByRole('button', { name: 'Hide map' }).click();
  // The tab remembers the choice, so later navigations without the parameter stay media-off.
  for (const section of ['people', 'posts', 'events', 'spaces', 'chats', 'profile']) {
    await page.goto(`/#${section}`);
    await expect(page.locator('html')).toHaveAttribute('data-media', 'none');
    const screen = page.locator(`.app-shell[data-section="${section}"]`);
    const kind = section === 'events' || section === 'spaces' ? 'image' : 'avatar';
    // Refined events and spaces without a photo of their own show a drawn picture of their kind.
    if (kind === 'image' && await inNewLook(page)) await expect(screen.locator('[data-component="TypePicture"], img[src*="data-placeholder%3D%22image"]').first()).toBeVisible();
    else await expect.poll(() => placeholderKinds(screen), { message: section }).toContain(kind);
    await expect(page.locator('video')).toHaveCount(0);
    await healthy(page);
  }
  await page.goto('/#posts');
  // The feed is windowed: the video post renders its card once it is near the viewport.
  await revealPost(page, 'studio-motion');
  await expect(page.locator('[data-media-placeholder="video"]').first()).toBeAttached();
  expect(await placeholderKinds(page)).toEqual(new Set(['avatar', 'image']));
  expect(hits).toEqual([]);
});

test('an avatar placeholder shows the initials on the gradient', async ({ page }) => {
  await page.goto('/dev/preview/ProfileCard?chrome=0&media=none');
  await expect(page.locator('[data-preview-ready="true"]')).toBeAttached();
  const portrait = page.getByRole('button', { name: "View Marco's profile", exact: true }).locator('.portrait');
  const svg = decode((await portrait.getAttribute('src'))!);
  expect(svg).toContain('data-placeholder="avatar"');
  expect(svg).toMatch(/>M<\/text>/);
  expect(svg).toContain('<linearGradient id="g" x1="0" y1="0" x2="1" y2="1">');
  await healthy(page);
});

test('a video post shows its placeholder, never a video element', async ({ page }) => {
  const hits = watchRequests(page);
  await page.goto(`/dev/preview/PostCard?chrome=0&media=none&width=${page.viewportSize()!.width}&variant=video`);
  await expect(page.locator('[data-preview-ready="true"]')).toBeAttached();
  const card = page.getByRole('article');
  await expect(card.locator('[data-media-placeholder="video"]')).toBeVisible();
  await expect(card.locator('.play-symbol')).toHaveText('▶');
  await card.getByRole('button', { name: 'Open video fullscreen', exact: true }).click();
  const viewer = page.getByRole('dialog', { name: 'Fullscreen post media', exact: true });
  const still = viewer.locator('[data-media-placeholder="video"]');
  await expect(still).toBeVisible();
  // The fullscreen placeholder draws its own play glyph and offers no playback controls.
  expect(decode((await still.getAttribute('src'))!)).toContain('<polygon');
  await expect(viewer.getByRole('button', { name: /Play video|Unmute video/ })).toHaveCount(0);
  await expect(page.locator('video')).toHaveCount(0);
  await healthy(page);
  expect(hits).toEqual([]);
});

test('stickers keep working with geometric placeholders', async ({ page }) => {
  const hits = watchRequests(page);
  await page.goto('/?media=none#chats');
  await page.getByRole('button', { name: /Open conversation with Christopher/ }).first().click();
  const conversation = page.getByRole('region', { name: 'Conversation with Christopher', exact: true });
  await conversation.getByRole('button', { name: 'Show emoji and stickers' }).click();
  const panel = page.getByRole('region', { name: 'Emoji and stickers' });
  await panel.getByRole('tab', { name: 'Stickers' }).click();
  await panel.getByRole('button', { name: 'Garden friends' }).click();
  await expect.poll(() => panel.locator('.sticker-cell img').evaluateAll((images) => images.length > 0 && images.every((image) => (image as HTMLImageElement).complete && (image as HTMLImageElement).naturalWidth > 0))).toBe(true);
  expect(await placeholderKinds(page)).toContain('sticker');
  await panel.getByRole('button', { name: 'Send sticker: Busy bee' }).click();
  await expect(conversation.getByRole('img', { name: 'Sticker: Busy bee' }).last()).toBeVisible();
  await healthy(page);
  expect(hits).toEqual([]);
});

test('?media=full brings the demo files back while they are shipped', async ({ page }) => {
  test.skip(!DEMO_MEDIA_SHIPPED, 'The demo media files were removed (scripts/prepare-public.sh).');
  const hits = watchRequests(page);
  await page.goto('/?media=full#people');
  await expect(page.locator('html')).toHaveAttribute('data-media', 'full');
  await expect.poll(() => hits.length).toBeGreaterThan(0);
  await page.goto('/?media=none#people');
  await expect(page.locator('html')).toHaveAttribute('data-media', 'none');
});
