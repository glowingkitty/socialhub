import { test, expect, type Page } from '@playwright/test';

// Profile picture likes, replies and history (docs/specs/profile-picture-history.md): swipe
// through someone's pictures, like one, reply to it (the chat opens with the picture quoted and
// the sent message keeps the quote), and on your own past pictures choose who sees them and
// delete them. Apple counterpart: apple/SocialHubUITests/ProfilePictureHistoryUITests.swift.

async function openViewer(page: Page) {
  await page.goto('/people?person=christopher');
  await page.getByRole('region', { name: 'Profile details' }).getByRole('button', { name: 'View profile picture' }).click();
  return page.getByRole('dialog', { name: 'Profile picture' });
}

test('someone else’s pictures: browse, like and reply with the picture quoted', async ({ page }) => {
  const viewer = await openViewer(page);
  await expect(viewer.getByText('1 of 3')).toBeVisible();
  await expect(viewer.getByRole('button', { name: 'Previous picture' })).toBeHidden();

  await viewer.getByRole('button', { name: 'Next picture' }).click();
  await expect(viewer.getByText('2 of 3')).toBeVisible();
  await expect(viewer.getByText(/^From \w+ \d{4}$/)).toBeVisible();
  // Arrow keys move too.
  await viewer.getByRole('button', { name: 'Next picture' }).focus();
  await page.keyboard.press('ArrowLeft');
  await expect(viewer.getByText('1 of 3')).toBeVisible();
  await page.keyboard.press('ArrowRight');
  await expect(viewer.getByText('2 of 3')).toBeVisible();

  const like = viewer.getByRole('button', { name: 'Like picture' });
  const before = Number(await like.locator('.like-count').textContent());
  await like.click();
  const unlike = viewer.getByRole('button', { name: 'Unlike picture' });
  await expect(unlike).toHaveAttribute('aria-pressed', 'true');
  await expect(unlike.locator('.like-count')).toHaveText(String(before + 1));
  // No owner controls on someone else's picture.
  await expect(viewer.getByRole('radiogroup', { name: 'Who can see this picture' })).toHaveCount(0);
  await expect(viewer.getByRole('button', { name: 'Delete picture' })).toHaveCount(0);

  await viewer.getByRole('button', { name: 'Reply to picture' }).click();
  const draft = page.getByTestId('picture-reply-draft');
  await expect(draft).toContainText('Replying to Christopher’s profile picture');
  await expect(draft.locator('img')).toBeVisible();

  const box = page.getByRole('textbox', { name: 'Message' }).last();
  await box.fill('Love this one!');
  await box.press('Enter');
  await expect(draft).toHaveCount(0);
  const sent = page.locator('[data-testid=picture-quote]').filter({ hasText: 'Replied to Christopher’s profile picture' }).last();
  await expect(sent).toBeVisible();
  await expect(page.getByRole('log', { name: 'Messages' }).getByText('Love this one!')).toBeVisible();
});

test('a picture reply can be dismissed before sending', async ({ page }) => {
  const viewer = await openViewer(page);
  await viewer.getByRole('button', { name: 'Reply to picture' }).click();
  const draft = page.getByTestId('picture-reply-draft');
  await expect(draft).toBeVisible();
  await draft.getByRole('button', { name: 'Remove picture quote' }).click();
  await expect(draft).toHaveCount(0);
});

test('your own past pictures: who sees them, likes and one-tap delete', async ({ page }) => {
  await page.addInitScript(() => { (window as unknown as { __socialhubProfileMedia: boolean }).__socialhubProfileMedia = true; });
  await page.goto('/#people');
  await page.getByRole('button', { name: 'Your profile', exact: true }).click();
  await page.getByRole('region', { name: 'Profile details' }).getByRole('button', { name: 'Change profile pictures' }).click();
  const viewer = page.getByRole('dialog', { name: 'Profile pictures' });
  await viewer.getByRole('button', { name: 'Past (1)' }).click();

  const who = viewer.getByRole('radiogroup', { name: 'Who can see this picture' });
  // A replaced picture starts as Only me.
  await expect(who.getByRole('radio', { name: 'Only me' })).toHaveAttribute('aria-checked', 'true');
  await who.getByRole('radio', { name: 'Everyone' }).click();
  await expect(who.getByRole('radio', { name: 'Everyone' })).toHaveAttribute('aria-checked', 'true');
  await expect(who.getByRole('radio', { name: 'Only me' })).toHaveAttribute('aria-checked', 'false');

  // You see who liked it, never a like button on your own picture.
  await expect(viewer.getByRole('button', { name: 'Like picture' })).toHaveCount(0);
  await viewer.getByRole('button', { name: /1 like\. Show who liked it/ }).click();
  const likers = page.getByRole('dialog', { name: /^(Liked by|1 like)$/ });
  await expect(likers.getByRole('listitem')).toHaveCount(1);
  await likers.getByRole('button', { name: 'Close' }).click();

  await viewer.getByRole('button', { name: 'Delete picture' }).click();
  await expect(viewer.getByRole('button', { name: 'Past (0)' })).toBeVisible();
  await expect(viewer.getByText('No past pictures.')).toBeVisible();
});

test('replacing your picture keeps the old one as a past picture, only for you', async ({ page }) => {
  await page.addInitScript(() => { (window as unknown as { __socialhubProfileMedia: boolean }).__socialhubProfileMedia = true; });
  await page.goto('/#people');
  await page.getByRole('button', { name: 'Your profile', exact: true }).click();
  await page.getByRole('region', { name: 'Profile details' }).getByRole('button', { name: 'Change profile pictures' }).click();
  const viewer = page.getByRole('dialog', { name: 'Profile pictures' });
  const photo = async (color: string) => Buffer.from(await page.evaluate(async (fill) => {
    const canvas = Object.assign(document.createElement('canvas'), { width: 600, height: 600 });
    const context = canvas.getContext('2d')!;
    context.fillStyle = fill;
    context.fillRect(0, 0, 600, 600);
    const blob = await new Promise<Blob>((resolve) => canvas.toBlob((b) => resolve(b!), 'image/jpeg'));
    return Array.from(new Uint8Array(await blob.arrayBuffer()));
  }, color));
  for (const color of ['#2850dc', '#28aa46']) {
    await viewer.getByLabel('Choose a private photo').setInputFiles({ name: 'p.jpg', mimeType: 'image/jpeg', buffer: await photo(color) });
    await viewer.getByRole('button', { name: 'Use this photo' }).click();
    await expect(viewer.getByRole('status')).toHaveText('Saved.');
  }
  // The first upload replaced nothing; the second made the first a past picture.
  await viewer.getByRole('button', { name: 'Past (2)' }).click();
  await expect(viewer.getByRole('radiogroup', { name: 'Who can see this picture' }).getByRole('radio', { name: 'Only me' }))
    .toHaveAttribute('aria-checked', 'true');
});

test('the viewer and the reply quote are translated (German)', async ({ page }) => {
  await page.goto('/people?person=christopher&lang=de');
  await page.getByRole('region', { name: 'Profile details' }).or(page.getByRole('region', { name: 'Profildetails' }))
    .locator('.portrait-edit').first().click();
  const viewer = page.locator('dialog.avatar-viewer');
  await expect(viewer.getByText('1 von 3')).toBeVisible();
  await viewer.getByRole('button', { name: 'Nächstes Bild' }).click();
  await expect(viewer.getByText(/^Von \S+ \d{4}$/)).toBeVisible();
  await viewer.getByRole('button', { name: 'Auf das Bild antworten' }).click();
  await expect(page.getByTestId('picture-reply-draft')).toContainText('Antwort auf das Profilbild von Christopher');
});
