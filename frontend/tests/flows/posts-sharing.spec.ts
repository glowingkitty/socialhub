import { expect, test } from '@playwright/test';
import { readBarcodes } from 'zxing-wasm/reader';
import { openLatestOwnPost } from '../latest-own-post';
import { chooseAudience } from '../post-composer';
import { inNewLook } from '../refined';

// Changing who can see a post afterwards and share links for single posts (fixture demo; the
// live path with the core and server is covered by crates/socialhub-server/tests/post_sharing.rs).
test.use({ locale: 'en-US', timezoneId: 'UTC' });

test('the author changes who can see a post in both directions and is told people may have seen it', async ({ page }) => {
  await page.goto('/#posts');
  const pin = await openLatestOwnPost(page);
  // The author sees the audience as an icon of its own (not part of the name), which opens the details sheet.
  const audience = pin.locator('[data-post-action="audience"]');
  await expect(audience).toHaveAttribute('data-audience', 'met');
  await expect(audience).toHaveAccessibleName('Post details');
  await expect(audience.locator('[data-audience-icon="people"]')).toBeVisible();
  await expect(pin.locator('.author')).not.toContainText(/Met|Close friends|Public/);
  await audience.click();
  await page.getByRole('dialog', { name: 'Post details' }).getByRole('button', { name: 'Change who can see this' }).click();
  const dialog = page.getByRole('dialog', { name: 'Who can see this post' });
  await expect(dialog.getByRole('radio', { name: /People you’ve met/ })).toBeChecked();
  await expect(dialog.getByRole('button', { name: 'Change', exact: true })).toBeDisabled();
  await dialog.getByRole('radio', { name: /Close friends/ }).check();
  await expect(dialog.getByRole('note')).toContainText('may already have seen it');
  await dialog.getByRole('button', { name: 'Change', exact: true }).click();
  await expect(dialog).toHaveCount(0);
  await expect(audience).toHaveAttribute('data-audience', 'close');
  await expect(audience.locator('[data-audience-icon="star"]')).toBeVisible();
  await expect(page.getByText('Only your close friends can see your post now.')).toBeVisible();

  await pin.getByRole('button', { name: 'Post options' }).click();
  await page.getByRole('menuitem', { name: 'Change who can see this' }).click();
  await dialog.getByRole('radio', { name: /^Public/ }).check();
  await expect(dialog.getByRole('note')).toContainText('anyone can see it');
  await dialog.getByRole('button', { name: 'Change', exact: true }).click();
  await expect(audience).toHaveAttribute('data-audience', 'public');
  await expect(audience.locator('[data-audience-icon="globe"]')).toBeVisible();
  await expect(pin.locator('.author strong')).toHaveText('Alex');

  await pin.getByRole('button', { name: 'Post options' }).click();
  await page.getByRole('menuitem', { name: 'Change who can see this' }).click();
  await dialog.getByRole('radio', { name: /People you’ve met/ }).check();
  await expect(dialog.getByRole('note')).toContainText('the public copy is removed');
  await dialog.getByRole('button', { name: 'Change', exact: true }).click();
  await expect(audience).toHaveAttribute('data-audience', 'met');
});

test('other people see the audience; its icon matches the composer picker', async ({ page }) => {
  await page.goto('/#posts');
  const other = page.locator('#main-content [data-post-id="craft-night"]');
  await expect(other).toBeVisible();
  await expect(other.locator('[data-audience=met] [data-audience-icon=people]')).toBeVisible();
  await other.getByRole('button', { name: 'Post details', exact: true }).click();
  const details = page.getByRole('dialog', { name: 'Post details', exact: true });
  await expect(details.getByRole('button', { name: 'Change who can see this' })).toHaveCount(0);
  await details.getByRole('button', { name: 'Close', exact: true }).click();
  await expect(other.getByText(/Close friends|People you have met|Public/)).toHaveCount(0);
  // One icon language: the composer picker and the post icons use the same icon per audience.
  const composer = page.getByRole('form', { name: 'Create a post' });
  if (await inNewLook(page)) {
    // The box has its audience buttons in the row: the people for Met, the filled heart for close friends.
    const audience = composer.getByRole('group', { name: 'Audience', exact: true });
    await expect(audience.getByRole('button', { name: 'Close friends', exact: true }).locator('svg')).toHaveAttribute('fill', 'currentColor');
    await chooseAudience(composer, 'Close friends');
    await chooseAudience(composer, "People I've met");
    const met = audience.getByRole('button', { name: 'Met', exact: true });
    await expect(met).toHaveAttribute('aria-pressed', 'true');
    await expect(met.locator(':scope > *').first()).toBeVisible();
    await expect((await openLatestOwnPost(page)).locator('[data-post-action="audience"] [data-audience-icon="people"]')).toBeVisible();
    return;
  }
  await composer.getByRole('button', { name: /^Audience:/ }).click();
  const picker = composer.getByRole('dialog', { name: 'Choose audience' });
  for (const [label, icon] of [['People I’ve met', 'people'], ['Close friends', 'star']]) {
    await expect(picker.getByRole('button', { name: label, exact: true }).locator(`[data-audience-icon="${icon}"]`)).toHaveCount(1);
  }
  await expect(picker.locator('.heart, [data-icon="heart"]')).toHaveCount(0);
  const svg = async (loc: import('@playwright/test').Locator) => (await loc.innerHTML()).replace(/\s+/g, ' ');
  const metIcon = await svg(picker.getByRole('button', { name: 'People I’ve met', exact: true }).locator('[data-audience-icon]'));
  await page.keyboard.press('Escape');
  const pinIcon = (await openLatestOwnPost(page)).locator('[data-post-action="audience"] [data-audience-icon]');
  expect(await svg(pinIcon)).toBe(metIcon);
  // Everyone (offered where public posting exists): the globe.
  await page.goto('/dev/preview/PostComposer?chrome=0&variant=publicPaused');
  await expect(page.getByRole('dialog', { name: 'Choose audience' }).getByRole('button', { name: 'Everyone', exact: true }).locator('[data-audience-icon="globe"]')).toHaveCount(1);
});

test('only the author shares an encrypted post by link; the viewer sees it plainly and stopping ends the link', async ({ page, context, baseURL }) => {
  await page.goto('/#posts');
  const pin = await openLatestOwnPost(page);
  await pin.locator('[data-post-action="share"]').click();
  const panel = page.getByRole('dialog', { name: 'Share post' });
  // One tap: the link and QR code are there at once, with the one-time warning beside them.
  const field = panel.getByRole('textbox', { name: 'Post link' });
  await expect(field).toHaveValue(/#k=/);
  await expect(panel.getByRole('button', { name: /Create share link|Make a new link/ })).toHaveCount(0);
  const warning = panel.locator('[data-share-warning]');
  await expect(warning).toContainText('Anyone with the link can read this post');
  await warning.getByRole('button', { name: 'Got it' }).click();
  await expect(warning).toHaveCount(0);
  const link = new URL(baseURL!).protocol + '//' + await field.inputValue();
  expect(link).toMatch(new RegExp(`^${new URL('/s/', baseURL).href}[A-Za-z0-9_-]{16,64}#k=.+`));
  const [decoded] = await readBarcodes(await panel.getByRole('button', { name: 'QR code for this post' }).screenshot(), { formats: ['QRCode'] });
  expect(decoded?.text).toBe(link);
  await expect(pin.locator('[data-shared-by-link]')).toBeVisible();
  await expect(panel.locator('[data-share-active]')).toBeVisible();
  // The link icon (author only) opens the share sheet with Stop sharing.
  await panel.getByRole('button', { name: 'Close sharing' }).click();
  await expect(panel).toHaveCount(0);
  await pin.getByRole('button', { name: 'Shared by link. Manage the link' }).click();
  await expect(panel.getByRole('button', { name: 'Stop sharing' })).toBeVisible();

  // A viewer opens the link: the author's profile opens on its Posts tab with the shared post
  // pinned at the top (highlighted briefly), then the author's other posts; no audience, no
  // actions; the key and token leave the address bar. Back goes to the Posts section.
  const viewer = await context.newPage();
  const requests: string[] = [];
  viewer.on('request', (request) => requests.push(request.url() + ' ' + (request.headers().referer ?? '')));
  await viewer.goto(link);
  const profile = viewer.getByRole('region', { name: 'Profile details' });
  const shared = profile.locator('[data-shared-visit]');
  await expect(shared.getByText('Shared with you via link')).toBeVisible();
  await expect(shared).toHaveAttribute('data-post-highlight', 'true');
  await expect(shared).not.toHaveAttribute('data-post-highlight', 'true', { timeout: 6000 });
  await expect(viewer).toHaveURL(/panel=profile(%3A|:)me/);
  expect(new URL(viewer.url()).hash).toBe('#posts');
  // The author's other posts follow, without the shared one twice.
  const other = profile.locator('[data-post-id="my-community-note"]');
  await expect(other).toHaveCount(1);
  expect((await shared.boundingBox())!.y).toBeLessThan((await other.boundingBox())!.y);
  await expect(profile.locator('[data-post-id="my-workbench-update"]')).toHaveCount(1);
  const card = shared.locator('article.post-card');
  await expect(card.locator('.post-text')).toContainText('I labelled the spare tools');
  await expect(card.locator('.post-own-icons, [data-audience-icon]')).toHaveCount(0);
  await expect(card.locator('footer')).toHaveCount(0);
  await expect(card.getByRole('button', { name: 'Post options' })).toHaveCount(0);
  await expect(shared.getByText(/Close friends|People you have met|Public/)).toHaveCount(0);
  await expect(viewer.locator('meta[name="referrer"]')).toHaveAttribute('content', 'no-referrer');
  // Back: the main Posts section.
  await profile.getByRole('button', { name: /^Back to / }).first().click();
  await expect(profile).toHaveCount(0);
  await expect(viewer.getByRole('form', { name: 'Create a post' })).toBeVisible();
  expect(new URL(viewer.url()).hash).toBe('#posts');
  // Only for this visit: a reload never shows the pin again.
  await viewer.reload();
  await expect(viewer.locator('#main-content [data-pinned-post]')).toBeVisible();
  await expect(viewer.locator('[data-shared-visit]')).toHaveCount(0);
  const key = new URL(link).hash.slice(3);
  expect(requests.every((entry) => !entry.includes(key))).toBe(true);

  // A second link needs no second warning.
  await panel.getByRole('button', { name: 'Stop sharing' }).click();
  const stop = page.getByRole('dialog', { name: 'Stop sharing link' });
  await expect(stop).toContainText('Every link to this post stops working');
  await stop.getByRole('button', { name: 'Stop sharing' }).click();
  await expect(pin.locator('[data-shared-by-link]')).toHaveCount(0);
  // A fresh load (the address differs from the open page only in the fragment).
  await viewer.goto('about:blank');
  await viewer.goto(link);
  await expect(viewer.locator('#main-content [data-shared-visit]').getByRole('heading', { name: 'This link doesn’t work anymore' })).toBeVisible();
  // After stopping, a new link is one tap again, without the warning a second time.
  await panel.getByRole('button', { name: 'Make a new link' }).click();
  await expect(panel.getByRole('textbox', { name: 'Post link' })).toHaveValue(/#k=/);
  await expect(panel.locator('[data-share-warning]')).toHaveCount(0);
});

test('others never get a link for an encrypted post but can share public posts', async ({ page, baseURL }) => {
  await page.goto('/#posts');
  const met = page.locator('#main-content [data-post-id="craft-night"]');
  await met.locator('[data-post-action="share"]').click();
  const panel = page.getByRole('dialog', { name: 'Share post' });
  await expect(panel.getByRole('button', { name: 'Lena', exact: true })).toBeVisible();
  await expect(panel.getByRole('button', { name: 'Friday Makers, group' })).toHaveCount(0);
  await expect(panel.getByRole('textbox', { name: 'Post link' })).toHaveCount(0);
  await expect(panel.getByRole('button', { name: /Create share link|Make a new link/ })).toHaveCount(0);
  await panel.getByRole('button', { name: 'Close sharing' }).click();
  await met.getByRole('button', { name: 'Post options' }).click();
  await expect(page.getByRole('menuitem', { name: 'Change who can see this' })).toHaveCount(0);
  await page.keyboard.press('Escape');

  const open = page.locator('#main-content [data-post-id="drawing"]');
  await open.scrollIntoViewIfNeeded();
  await open.locator('[data-post-action="share"]').click();
  await expect(page.getByRole('dialog', { name: 'Share post' }).getByRole('textbox', { name: 'Post link' }))
    .toHaveValue(/^[^/]+\/s\/[a-z0-9-]{3,15}$/);
});

test('a share link without its key or with an unknown token shows that it no longer works', async ({ page }) => {
  await page.goto('/s/demo_unknown-post___');
  const note = page.locator('#main-content [data-shared-visit]');
  await expect(note.getByRole('heading', { name: 'This link doesn’t work anymore' })).toBeVisible();
  expect(new URL(page.url()).hash).toBe('#posts');
  // The normal feed is still there, and the note can be dismissed.
  await expect(page.locator('#main-content [data-pinned-post]')).toBeVisible();
  await note.getByRole('button', { name: 'Dismiss' }).click();
  await expect(note).toHaveCount(0);
});

test('a public quote opens the composer with the original reference', async ({ page, baseURL }) => {
  await page.goto('/#posts');
  const post = page.locator('#main-content [data-post-id="drawing"]');
  await post.getByRole('button', { name: 'Share', exact: true }).click();
  const sheet = page.getByRole('dialog', { name: 'Share post' });
  await sheet.getByRole('button', { name: 'Quote', exact: true }).click();
  const composer = page.getByRole('dialog', { name: 'Quote' });
  const link = new URL('/p/drawing', baseURL).href;
  const field = composer.getByRole('textbox', { name: 'Your post' });
  await expect(field).toHaveValue(`\n\n${link}`);
  await field.fill(`A lovely sketch.\n\n${link}`);
  await composer.getByRole('button', { name: 'Post', exact: true }).click();
  await expect(composer).toHaveCount(0);
  if (await sheet.count()) await sheet.getByRole('button', { name: 'Close sharing' }).click();
  const own = await openLatestOwnPost(page);
  await expect(own.getByRole('link', { name: 'Open original' })).toHaveAttribute('href', link);
});

test('profile Events lists joined events and excludes nearby catalog events', async ({ page }) => {
  await page.goto('/?panel=profile%3Ame#people');
  const profile = page.getByRole('region', { name: 'Profile details' });
  await profile.getByRole('tab', { name: 'Events', exact: true }).click();
  const events = profile.getByRole('region', { name: 'Profile events' });
  await expect(events.getByText('Sunday Drawing Circle', { exact: true })).toBeVisible();
  await expect(events.getByText('Neurodivergent Crafting Night', { exact: true })).toHaveCount(0);
});

for (const [kind, id, section] of [['event', 'crafting', 'events'], ['space', 'xhain', 'spaces'], ['project', 'repair-library', 'profile']] as const) {
  test(`sharing someone else’s ${kind} offers recent chats in a bottom sheet, with no repost or quote`, async ({ page }) => {
    await page.goto(`/?panel=${kind}%3A${id}#${section}`);
    const detail = kind === 'project' ? page.getByRole('region', { name: 'Project details' }) : page;
    // A project's own posts have their Share buttons further down.
    await detail.getByRole('button', { name: 'Share', exact: true }).and(detail.locator(':not([data-post-action])')).first().click();
    const sharing = page.getByRole('dialog', { name: `Share ${kind}` });
    await expect(sharing.getByRole('button', { name: 'Friday Makers, group' })).toBeVisible();
    await expect(sharing).toHaveClass(/bottom-sheet/);
    await expect(sharing.getByRole('button', { name: /^(Repost|Quote)$/ })).toHaveCount(0);
    await expect.poll(async () => {
      const box = await sharing.boundingBox();
      return box ? Math.abs(box.x + box.width / 2 - page.viewportSize()!.width / 2) : Infinity;
    }).toBeLessThan(2);
  });
}
