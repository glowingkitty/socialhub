import { expect, test } from '@playwright/test';
import { preview } from '../helpers';

// Cross-posting through Buffer (docs/specs/crossposting.md) in the bare previews, against the
// synthetic stand-in for the core's Buffer operations (crosspost-preview.ts). The key checks,
// limits and sending against a mocked Buffer API run in Rust (crates/socialhub-server/tests/crosspost.rs).

test('Settings: a wrong key is explained, a right one shows the channels, defaults and mode', async ({ page }) => {
  await preview(page, 'BufferSettings');
  const section = page.locator('[data-component=BufferSettings]');
  await expect(section).toHaveAttribute('data-state', 'disconnected');
  // What is sent, to whom and when is said before connecting.
  await expect(section.locator('[data-buffer-notice]')).toContainText('sends the post’s text and its photos or video');
  await expect(section.locator('[data-buffer-notice]')).toContainText('Met and close-friends posts are never sent');
  await expect(section.getByRole('link', { name: 'Settings → API' })).toHaveAttribute('href', 'https://publish.buffer.com/settings/api');
  const key = section.getByLabel('Buffer API key');
  await expect(key).toHaveAttribute('type', 'password');
  await expect(section.getByRole('button', { name: 'Connect' })).toBeDisabled();
  await key.fill('bad-key-123456');
  await section.getByRole('button', { name: 'Connect' }).click();
  await expect(section.getByRole('alert')).toHaveText('Buffer didn’t accept this API key. Check that you copied the whole key.');
  await key.fill('buf_synthetic_key_9b2c');
  await section.getByRole('button', { name: 'Connect' }).click();
  await expect(section).toHaveAttribute('data-state', 'connected');
  // Only the last four characters are ever shown again.
  await expect(section.locator('[data-buffer-connected]')).toContainText('key ending 9b2c');
  await expect(page.getByText('buf_synthetic_key_9b2c')).toHaveCount(0);
  const mastodon = section.getByRole('checkbox', { name: /Ada on Mastodon/ });
  await expect(mastodon).not.toBeChecked();
  await mastodon.check();
  await expect(mastodon).toBeChecked();
  await expect(section.getByRole('status')).toHaveText('Saved.');
  // Channels SocialHub can't post to are listed, not choosable.
  await expect(section.getByRole('list', { name: 'Channels SocialHub can’t post to' })).toContainText('Pinterest · not supported yet');
  await section.getByRole('radio', { name: 'Add to my Buffer queue' }).check();
  await expect(section.getByRole('radio', { name: 'Add to my Buffer queue' })).toBeChecked();
  // Disconnect asks first.
  await section.getByRole('button', { name: 'Disconnect…' }).click();
  await expect(section.getByRole('note')).toContainText('removes the key from all your devices');
  await section.getByRole('button', { name: 'Disconnect Buffer' }).click();
  await expect(section).toHaveAttribute('data-state', 'disconnected');
});

test('Settings: "Paste from clipboard" fills in the key, trimmed, and a wrong format is caught before sending', async ({ page }) => {
  await preview(page, 'BufferSettings');
  const section = page.locator('[data-component=BufferSettings]');
  const key = section.getByLabel('Buffer API key');
  const paste = section.getByRole('button', { name: 'Paste from clipboard' });
  const setClipboard = (text: string | null) => page.evaluate((value) => {
    Object.defineProperty(navigator, 'clipboard', {
      configurable: true,
      value: { readText: async () => { if (value === null) throw new Error('denied'); return value; } },
    });
  }, text);
  // Copied with a line break and spaces around it: one tap, cleaned, ready to connect.
  await setClipboard('  "buf_synthetic_key_9b2c"\n');
  await paste.click();
  await expect(key).toHaveValue('buf_synthetic_key_9b2c');
  await expect(section.getByRole('alert')).toHaveCount(0);
  await expect(section.getByRole('button', { name: 'Connect' })).toBeEnabled();
  // A whole sentence is not a key: said at once, nothing is sent.
  await setClipboard('my key is buf_synthetic_key_9b2c');
  await paste.click();
  await expect(section.getByRole('alert')).toContainText('has spaces or line breaks');
  await section.getByRole('button', { name: 'Connect' }).click();
  await expect(section).toHaveAttribute('data-state', 'disconnected');
  // A browser that refuses: the reason, and the field is ready for a normal paste.
  await setClipboard(null);
  await paste.click();
  await expect(section.getByRole('status')).toContainText('Paste into the field instead');
  await expect(key).toBeFocused();
  // Typing into the field still works and keeps focus.
  await key.fill('');
  await key.pressSequentially('buf_typed_key_1234');
  await expect(key).toBeFocused();
  await expect(key).toHaveValue('buf_typed_key_1234');
  await section.getByRole('button', { name: 'Connect' }).click();
  await expect(section).toHaveAttribute('data-state', 'connected');
});

test('Settings: guests and the demo are told Buffer needs an account', async ({ page }) => {
  await preview(page, 'BufferSettings', 'guest');
  await expect(page.locator('[data-component=BufferSettings]')).toHaveAttribute('data-state', 'unavailable');
  await expect(page.getByRole('status')).toHaveText('Buffer needs a SocialHub account. Log in or create one first.');
  await expect(page.getByLabel('Buffer API key')).toHaveCount(0);
});

test('Composer: "Also post to…" only for public posts; met posts get the reason', async ({ page }) => {
  await preview(page, 'PostComposer', 'crosspostPrivate');
  await page.getByLabel('Your post').focus();
  const button = page.locator('[data-crosspost-button]');
  await expect(button).toBeDisabled();
  await expect(button).toHaveAccessibleDescription('Also post to… is for public posts only: it would make this post public.');
  // Switching to Everyone enables it with the account's default channels.
  await page.getByRole('button', { name: /^Audience:/ }).click();
  await page.getByRole('group', { name: 'Choose audience' }).getByRole('button', { name: 'Everyone' }).click();
  await expect(button).toBeEnabled();
  await expect(button).toHaveAccessibleName('Also post to: 2 Buffer channels');
  await expect(page.locator('[data-crosspost-summary]')).toHaveText('Also posting to Mastodon, Bluesky via Buffer.');
});

test('Composer: the picker shows what each platform would refuse and skips those channels', async ({ page }) => {
  await preview(page, 'PostComposer', 'crosspostPicker');
  const picker = page.getByRole('group', { name: 'Also post to' });
  await expect(picker).toBeVisible();
  await expect(picker.locator('[data-channel=ch_bluesky]')).toContainText('Won’t be sent: Bluesky allows 300 characters');
  await expect(picker.locator('[data-channel=ch_instagram]')).toContainText('Won’t be sent: Instagram needs a photo or video.');
  await expect(picker.locator('[data-channel=ch_mastodon] .crosspost-problems')).toHaveCount(0);
  // Only the channels that would accept it are counted.
  await expect(page.locator('[data-crosspost-button]')).toHaveAccessibleName('Also post to: 1 Buffer channel');
  await picker.getByRole('radio', { name: 'Add to queue' }).click();
  await expect(picker.getByRole('radio', { name: 'Add to queue' })).toHaveAttribute('aria-checked', 'true');
  await picker.getByRole('checkbox', { name: /Ada Example/ }).check();
  await expect(page.locator('[data-crosspost-button]')).toHaveAccessibleName('Also post to: 2 Buffer channels');
  await picker.getByRole('button', { name: 'Done' }).click();
  await expect(picker).toHaveCount(0);
  await expect(page.locator('[data-crosspost-summary]')).toHaveText('Also posting to Mastodon, LinkedIn via Buffer (queue). 2 channels will be skipped: see Also post to.');
});

test('Composer: posting publicly sends to the chosen Buffer channels', async ({ page }) => {
  await preview(page, 'PostComposer', 'crosspostPublic');
  await page.getByLabel('Your post').focus();
  await page.getByRole('button', { name: 'Post', exact: true }).click();
  await expect.poll(() => page.evaluate(() => (globalThis as { __crosspostSends?: unknown[] }).__crosspostSends))
    .toEqual([{ postId: 'preview-crosspost', channels: ['ch_mastodon', 'ch_bluesky'], mode: 'now' }]);
});

test('Status on the own post: sent, queued and failed with the reason; retry', async ({ page }) => {
  await preview(page, 'CrosspostStatus');
  const status = page.getByRole('region', { name: 'Also posted through Buffer (only you see this)' });
  await expect(status.locator('[data-channel=ch_mastodon]')).toContainText('Sent to Buffer to post now');
  await expect(status.locator('[data-channel=ch_bluesky]')).toContainText('In your Buffer queue for 6 Dec');
  const linkedin = status.locator('[data-channel=ch_linkedin]');
  await expect(linkedin).toHaveAttribute('data-status', 'failed');
  await expect(linkedin).toContainText('Failed: LinkedIn posts cannot exceed 3000 characters.');
  await linkedin.getByRole('button', { name: 'Retry LinkedIn · Ada Example' }).click();
  await expect(linkedin).toHaveAttribute('data-status', 'sent');
  await expect(linkedin.getByRole('button')).toHaveCount(0);
});
