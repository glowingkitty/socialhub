import { chooseAudience, isRefined } from '../post-composer';
import { expect, test } from '@playwright/test';
import { preview } from '../helpers';

// Cross-posting through Buffer (docs/specs/crossposting.md) in the bare previews, against the
// synthetic stand-in for the core's Buffer operations (crosspost-preview.ts). The key checks,
// limits and sending against a mocked Buffer API run in Rust (crates/socialhub-server/tests/crosspost.rs).

/** The refined box beside its profiles; these previews open the audience sheet over it. */
async function closedAudience(page: import('@playwright/test').Page) {
  const sheet = page.getByRole('dialog', { name: 'Who can see it?' });
  await sheet.getByRole('button', { name: 'Close', exact: true }).click();
  await expect(sheet).toHaveCount(0);
  return page.getByRole('form', { name: 'Create a post' });
}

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
  await expect(section.getByRole('button', { name: 'Connect', exact: true })).toBeDisabled();
  await key.fill('bad-key-123456');
  await section.getByRole('button', { name: 'Connect', exact: true }).click();
  await expect(section.getByRole('alert')).toHaveText('Buffer didn’t accept this API key. Check that you copied the whole key.');
  await key.fill('buf_synthetic_key_9b2c');
  await section.getByRole('button', { name: 'Connect', exact: true }).click();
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
  const delivery = section.getByRole('group', { name: 'Send to Buffer' });
  await expect(delivery.getByRole('radio', { name: 'Post immediately' })).toBeChecked();
  await delivery.getByRole('radio', { name: 'Add to Buffer queue' }).check();
  await expect(section.getByRole('radio', { name: 'Add to Buffer queue' })).toBeChecked();
  await expect(section.getByRole('status')).toHaveText('Saved.');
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
  await expect(section.getByRole('button', { name: 'Connect', exact: true })).toBeEnabled();
  // A whole sentence is not a key: said at once, nothing is sent.
  await setClipboard('my key is buf_synthetic_key_9b2c');
  await paste.click();
  await expect(section.getByRole('alert')).toContainText('has spaces or line breaks');
  await section.getByRole('button', { name: 'Connect', exact: true }).click();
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
  await section.getByRole('button', { name: 'Connect', exact: true }).click();
  await expect(section).toHaveAttribute('data-state', 'connected');
});

test('Settings: connect, select and remove a second Buffer account', async ({ page }) => {
  await preview(page, 'BufferSettings', 'connected');
  await page.getByRole('button', { name: 'Add another Buffer account' }).click();
  await page.getByLabel('Buffer API key').fill('synthetic-studio-3c2b');
  await page.getByRole('button', { name: 'Connect', exact: true }).click();
  const accounts = page.locator('.buffer-account');
  await expect(accounts).toHaveCount(2);
  const channel = page.getByRole('checkbox', { name: /Ada’s studio.*3c2b/ });
  await channel.check();
  await expect(page.getByRole('status')).toHaveText('Saved.');
  await accounts.nth(1).getByRole('button', { name: 'Disconnect…' }).click();
  await accounts.nth(1).getByRole('button', { name: 'Disconnect Buffer' }).click();
  await expect(accounts).toHaveCount(1);
  await expect(page.getByRole('checkbox', { name: /Ada on Mastodon/ })).toBeVisible();
  await expect(channel).toHaveCount(0);
});

test('Composer: an audience can include channels from different Buffer accounts', async ({ page }) => {
  await preview(page, 'PostComposer', 'crosspostMultiAccount');
  const sent = () => expect.poll(() => page.evaluate(() => (globalThis as { __crosspostSends?: unknown[] }).__crosspostSends))
    .toEqual([{ postId: 'preview-crosspost', channels: ['ch_mastodon', 'ch_bluesky', 'ch_studio'], mode: 'now' }]);
  if (await isRefined(page)) {
    const form = await closedAudience(page);
    await expect(form.getByRole('switch', { name: /Ada on Mastodon/ })).toBeChecked();
    await form.getByRole('switch', { name: /Ada’s studio/ }).click();
    await expect(form.getByRole('switch', { name: /Ada’s studio/ })).toBeChecked();
    await form.getByRole('button', { name: 'Post', exact: true }).click();
    return sent();
  }
  const dialog = page.getByRole('dialog', { name: 'Choose audience' });
  await expect(dialog.getByRole('checkbox', { name: /Ada on Mastodon.*7f3a/ })).toBeChecked();
  const mastodonMarks = dialog.locator('.crosspost-platform-icon[data-service=mastodon]');
  await expect(mastodonMarks).toHaveCount(2);
  for (const mark of await mastodonMarks.all()) await expect(mark).toHaveCSS('mask-image', /url/);
  const studio = dialog.getByRole('checkbox', { name: /Ada’s studio.*3c2b/ });
  const accountLabels = dialog.locator('.crosspost-name small').filter({ hasText: 'Buffer key ending' });
  await expect(accountLabels).toHaveCount(5);
  expect(await accountLabels.evaluateAll((labels) => labels.every((label) => label.scrollWidth <= label.clientWidth + 1))).toBe(true);
  await studio.check();
  await expect(studio).toBeChecked();
  await dialog.getByRole('button', { name: 'Done' }).click();
  await page.getByRole('button', { name: 'Post', exact: true }).click();
  await sent();
});

test('Settings: connect a managed Discord channel and a Telegram channel', async ({ page }) => {
  await preview(page, 'BufferSettings', 'connected');
  await page.getByRole('button', { name: 'Connect Discord channel' }).click();
  await page.getByLabel('Discord webhook URL').fill('https://discord.com/api/webhooks/1234567890/synthetic-webhook-secret');
  await page.getByRole('button', { name: 'Connect', exact: true }).click();
  await expect(page.getByRole('checkbox', { name: /Announcements.*Discord/ })).toBeVisible();
  await page.getByRole('button', { name: 'Connect Telegram channel' }).click();
  await page.getByLabel('Telegram bot token').fill('123456789:synthetic_bot_token');
  await expect(page.getByRole('button', { name: 'Connect', exact: true })).toBeDisabled();
  await page.getByLabel('Telegram channel').fill('@market_news');
  await page.getByRole('button', { name: 'Connect', exact: true }).click();
  await expect(page.getByRole('checkbox', { name: /@market_news.*Telegram/ })).toBeVisible();
  await expect(page.getByText('synthetic_bot_token', { exact: false })).toHaveCount(0);
});

test('Composer: managed channels require immediate delivery', async ({ page }) => {
  await preview(page, 'PostComposer', 'crosspostDirectQueue');
  if (await isRefined(page)) {
    // A profile that can't wait in the queue never counts as chosen, and says why when tapped.
    const form = await closedAudience(page);
    for (const service of ['Discord', 'Telegram']) {
      const profile = form.getByRole('switch', { name: new RegExp(service) });
      if (!await profile.getAttribute('data-wrong')) await profile.click();
      await expect(profile).not.toBeChecked();
      await expect(form.locator('.post-box-notes li').filter({ hasText: `${service}: ` })).toContainText('requires Post immediately');
    }
    await expect(form.getByRole('switch', { name: /Ada on Mastodon/ })).toBeEnabled();
    return;
  }
  const dialog = page.getByRole('dialog', { name: 'Choose audience' });
  await expect(dialog.getByRole('checkbox', { name: /Discord.*requires Post immediately/ })).toBeDisabled();
  await expect(dialog.getByRole('checkbox', { name: /Telegram.*requires Post immediately/ })).toBeDisabled();
  await expect(dialog.getByRole('checkbox', { name: /Ada on Mastodon/ })).toBeEnabled();
});

test('Settings: guests and the demo are told Buffer needs an account', async ({ page }) => {
  await preview(page, 'BufferSettings', 'guest');
  await expect(page.locator('[data-component=BufferSettings]')).toHaveAttribute('data-state', 'unavailable');
  await expect(page.getByRole('status')).toHaveText('Buffer needs a SocialHub account. Log in or create one first.');
  await expect(page.getByLabel('Buffer API key')).toHaveCount(0);
});


test('Composer: Buffer toggles are part of Everyone and hidden for private audiences', async ({ page }) => {
  await preview(page, 'PostComposer', 'crosspostPrivate');
  if (await isRefined(page)) {
    const form = page.getByRole('form', { name: 'Create a post' });
    await expect(form.getByRole('switch')).toHaveCount(0);
    await chooseAudience(form, 'Everyone');
    await expect(form.getByRole('switch', { name: /Ada on Mastodon/ })).toBeChecked();
    const profile = form.getByRole('switch', { name: /ada\.example\.org/ });
    await profile.click();
    await expect(profile).not.toBeChecked();
    await chooseAudience(form, 'Close friends');
    await expect(form.getByRole('switch')).toHaveCount(0);
    await chooseAudience(form, 'Everyone');
    await expect(profile).not.toBeChecked();
    return;
  }
  await page.getByRole('button', { name: /^Audience:/ }).click();
  const audience = page.getByRole('dialog', { name: 'Choose audience' });
  await expect(audience.getByRole('checkbox')).toHaveCount(0);
  await audience.getByRole('button', { name: 'Everyone' }).click();
  await expect(audience.getByRole('checkbox', { name: /Ada on Mastodon/ })).toBeChecked();
  const bluesky = audience.getByRole('checkbox', { name: /ada\.example\.org/ });
  await bluesky.uncheck();
  await audience.getByRole('button', { name: 'Close friends' }).click();
  await expect(page.getByRole('checkbox')).toHaveCount(0);
  await page.getByRole('button', { name: /^Audience:/ }).click();
  await audience.getByRole('button', { name: 'Everyone' }).click();
  await expect(bluesky).not.toBeChecked();
});

test('Composer: selected platforms constrain text and incompatible attachments turn off a platform', async ({ page }) => {
  await preview(page, 'PostComposer', 'crosspostPicker');
  if (await isRefined(page)) {
    const form = await closedAudience(page);
    const submit = form.getByRole('button', { name: 'Post', exact: true });
    await expect(form.locator('[data-note-for=ch_bluesky]')).toContainText('allows 300 characters; this post has 353');
    await expect(form.locator('[data-note-for=ch_mastodon]')).toContainText('4 photos');
    await expect(form.getByRole('switch', { name: /Ada on Mastodon/ })).not.toBeChecked();
    await expect(submit).toHaveCount(0);
    await form.getByRole('textbox', { name: 'Your post' }).fill('Market day!');
    await expect(submit).toBeEnabled();
    await expect(form.locator('[data-note-for=ch_bluesky]')).toHaveCount(0);
    for (const name of [/Bluesky/, /Instagram/]) await expect(form.getByRole('switch', { name })).toBeChecked();
    return;
  }
  const picker = page.getByRole('group', { name: 'Also post to your connected accounts' });
  await expect(picker).toBeVisible();
  await expect(page.getByRole('status').filter({ hasText: 'Bluesky allows 300 characters' })).toBeVisible();
  await expect(picker.getByText('Mastodon turned off: allows up to 4 photos. Remove photo 5', { exact: false })).toBeVisible();
  await expect(picker.getByRole('checkbox', { name: /Ada on Mastodon/ })).toBeDisabled();
  await expect(picker.getByRole('checkbox', { name: /Ada on Mastodon/ })).not.toBeChecked();
  const post = page.locator('.composer-submit');
  await expect(post).toHaveCount(0);
  await expect(page.getByRole('radio')).toHaveCount(0);
  await page.getByRole('button', { name: 'Done', exact: true }).click();
  await page.getByLabel('Your post').fill('Market day!');
  await expect(post).toBeEnabled();
  await expect(page.locator('[data-crosspost-summary]')).toContainText('Bluesky, Instagram via Buffer');
});

for (const [mode, variant] of [['now', 'crosspostPublic'], ['queue', 'crosspostQueued']] as const) {
  test(`Composer sends to the chosen Buffer channels using the global ${mode} setting`, async ({ page }) => {
    await preview(page, 'PostComposer', variant);
    await page.getByRole('textbox', { name: 'Your post' }).focus();
    await page.getByRole('button', { name: 'Post', exact: true }).click();
    await expect.poll(() => page.evaluate(() => (globalThis as { __crosspostSends?: unknown[] }).__crosspostSends))
      .toEqual([{ postId: 'preview-crosspost', channels: ['ch_mastodon', 'ch_bluesky'], mode }]);
  });
}

test('Status on the own post: platform, account, open, queued and failed delivery', async ({ page }) => {
  await preview(page, 'CrosspostStatus');
  const status = page.getByRole('region', { name: 'Also posted through Buffer (only you see this)' });
  await expect(status.getByRole('heading', { name: 'Also posted through Buffer' })).toBeVisible();
  await expect(status.getByText('Only you see this')).toBeVisible();
  await expect(status.locator('[data-status=sent] .crosspost-delivery-state')).toHaveCount(0);
  for (const [service, account] of [['instagram', '@ada.makes'], ['mastodon', '@ada@example.social'], ['bluesky', 'ada.example.org']]) {
    const row = status.locator(`[data-channel=ch_${service}]`);
    await expect(row.locator('.crosspost-status-label')).toHaveText(account);
    await expect(row.locator(`.crosspost-platform-icon[data-service=${service}]`)).toHaveCSS('mask-image', /url/);
    await expect(row.getByRole('button', { name: /Open post on/ })).toHaveText('Open');
  }
  await page.context().route('https://example.test/mastodon/post/1', route => route.fulfill({ body: 'Mastodon post' }));
  const open = status.getByRole('button', { name: 'Open post on Mastodon · @ada@example.social' });
  await open.focus();
  const [destination] = await Promise.all([page.waitForEvent('popup'), open.press('Enter')]);
  await expect(destination).toHaveURL('https://example.test/mastodon/post/1');
  await destination.close();

  const queued = status.locator('[data-channel=ch_bluesky_queued]');
  await expect(queued).toContainText('In your Buffer queue for 6 Dec');
  await expect(queued.getByRole('button')).toHaveCount(0);
  const linkedin = status.locator('[data-channel=ch_linkedin]');
  await expect(linkedin).toHaveAttribute('data-status', 'failed');
  await expect(linkedin).toContainText('Failed: LinkedIn posts cannot exceed 3000 characters.');
  await linkedin.getByRole('button', { name: 'Retry LinkedIn · Ada Example' }).click();
  await expect(linkedin).toHaveAttribute('data-status', 'sent');
  await expect(linkedin.getByRole('button')).toHaveCount(0);
});

test('Post details shows private crosspost states only to the author', async ({ page }) => {
  await preview(page, 'PostCard', 'ownCrossposts');
  await page.getByRole('button', { name: 'Post details' }).click();
  const details = page.getByRole('dialog', { name: 'Post details' });
  await expect(details.getByText('Only you see this')).toBeVisible();
  await expect(details.getByText('@ada.makes')).toBeVisible();
  await expect(details.getByRole('button', { name: /Open post on/ })).toHaveCount(3);

  await preview(page, 'PostCard', 'externalPost');
  await page.getByRole('button', { name: 'Post details' }).click();
  await expect(details.getByRole('heading', { name: 'Also posted on' })).toBeVisible();
  await expect(details.getByRole('button', { name: /Open post on/ })).toHaveCount(3);
  await expect(details.getByText('Only you see this')).toHaveCount(0);
  await expect(details.locator('.crosspost-delivery-state')).toHaveCount(0);
});
