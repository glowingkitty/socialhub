import { chromium, test, expect } from '@playwright/test';
import { fakeCameraFile, mockPlaces, stored } from '../contact-helpers';
import { fakeCameraArgs } from '../../scripts/fake-camera.mjs';

const profiles = [
  { app: 'LinkedIn', platform: 'linkedin', qr: 'https://www.linkedin.com/in/socialhub-example/?fromQR=1', url: 'https://www.linkedin.com/in/socialhub-example/', label: 'socialhub-example' },
  { app: 'TikTok', platform: 'tiktok', qr: 'https://www.tiktok.com/@socialhub.example?lang=en', url: 'https://www.tiktok.com/@socialhub.example', label: '@socialhub.example' },
  { app: 'Bluesky', platform: 'bluesky', qr: 'https://bsky.app/profile/SocialHub.Example', url: 'https://bsky.app/profile/socialhub.example', label: '@socialhub.example' },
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
