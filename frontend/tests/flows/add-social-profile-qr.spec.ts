import { chromium, test, expect } from '@playwright/test';
import { fakeCameraFile, mockPlaces, stored } from '../contact-helpers';
import { fakeCameraArgs } from '../../scripts/fake-camera.mjs';
import { inNewLook } from '../refined';

const profiles = [
  { app: 'LinkedIn', platform: 'linkedin', qr: 'https://www.linkedin.com/in/socialhub-example/?fromQR=1', url: 'https://www.linkedin.com/in/socialhub-example/', label: 'socialhub-example' },
  { app: 'TikTok', platform: 'tiktok', qr: 'https://www.tiktok.com/@socialhub.example?lang=en', url: 'https://www.tiktok.com/@socialhub.example', label: '@socialhub.example' },
  { app: 'Bluesky', platform: 'bluesky', qr: 'https://bsky.app/profile/SocialHub.Example', url: 'https://bsky.app/profile/socialhub.example', label: '@socialhub.example' },
  { app: 'Mastodon', platform: 'mastodon', qr: 'https://social.example.org/@robin?from=qr', url: 'https://social.example.org/@robin', label: '@robin@social.example.org' },
];

for (const { app, platform, qr, url, label } of profiles) {
  test(`decodes the ${app} QR and saves the profile to the contact`, async ({ baseURL, viewport, isMobile, hasTouch }) => {
    const file = fakeCameraFile(`social-profile-${platform}-${viewport?.width}`, qr);
    const browser = await chromium.launch({ channel: 'chromium', args: fakeCameraArgs(file) });
    try {
      const page = await browser.newPage({ baseURL, viewport, isMobile, hasTouch, permissions: ['camera'] });
      await mockPlaces(page);
      await page.goto('/#people');
      await page.getByRole('button', { name: 'Add contact', exact: true }).click();

      const form = page.getByRole('region', { name: 'Enter a contact' });
      await expect(form.getByRole('button', { name: `${app} linked: ${label}` })).toBeVisible({ timeout: 15_000 });
      await form.getByLabel('Name', { exact: true }).fill('Robin Example');
      await form.getByRole('button', { name: 'Save contact' }).click();
      await expect(page.getByRole('link', { name: `Open ${app} ${label}` })).toHaveAttribute('href', url);
      const data = await stored(page);
      expect(data.contacts[0].accounts).toEqual([
        expect.objectContaining({ platform, raw: qr, href: url, via: 'camera' }),
      ]);
    } finally {
      await browser.close();
    }
  });
}

test('add Bluesky and Mastodon by handle from a saved contact', async ({ page }) => {
  await mockPlaces(page);
  await page.goto('/#add_contact');
  await page.getByRole('button', { name: 'Add a contact manually' }).click();
  const form = page.getByRole('region', { name: 'Enter a contact' });
  await form.getByLabel('Name', { exact: true }).fill('Robin Example');
  await form.getByRole('button', { name: 'Save contact' }).click();
  const contact = page.getByRole('region', { name: 'Ways to reach Robin' });
  await expect(contact).toBeVisible();
  // Refined: the ways not added yet wait behind the last button.
  if (await inNewLook(page)) await contact.getByRole('button', { name: 'Edit ways to reach', exact: true }).click();
  for (const { platform, handle, label, href } of [
    { platform: 'bluesky', handle: '@robin.bsky.social', label: 'Bluesky', href: 'https://bsky.app/profile/robin.bsky.social' },
    { platform: 'mastodon', handle: '@robin@social.example.org', label: 'Mastodon', href: 'https://social.example.org/@robin' },
  ]) {
    await contact.getByRole('button', { name: `Add ${label}`, exact: true }).click();
    await contact.getByRole('textbox', { name: label }).fill(handle);
    await contact.getByRole('button', { name: 'Save', exact: true }).click();
    await expect(contact.getByRole('link', { name: `Open ${label} ${handle}` })).toHaveAttribute('href', href);
  }
});
