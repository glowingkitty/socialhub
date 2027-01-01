import { expect, test } from '@playwright/test';
import { events, listen, preview } from '../helpers';

// Bare previews of the report sheet, the statement of reasons, the edit dialog, the paid
// partnership question and the moderation notes in the composer (docs/specs/posting.md).
test.use({ locale: 'en-US', timezoneId: 'UTC' });

test('report sheet: picking a category sends the report and shows the answer with the follow-ups', async ({ page }) => {
  await preview(page, 'ReportSheet');
  await listen(page);
  const sheet = page.getByRole('dialog', { name: 'Report post' });
  const categories = sheet.locator('.report-sheet-category');
  await expect(categories).toHaveCount(11);
  for (const box of await categories.evaluateAll((items) => items.map((item) => item.getBoundingClientRect().height))) expect(box).toBeGreaterThanOrEqual(44);
  await sheet.getByRole('button', { name: 'Violence', exact: true }).click();
  await expect(sheet.getByRole('status').filter({ hasText: 'Checking…' })).toBeVisible();
  await expect(sheet.getByRole('heading', { name: 'This post doesn’t break the community guidelines' })).toBeFocused();
  await sheet.getByRole('button', { name: 'Request human review' }).click();
  await expect(sheet.getByRole('status').filter({ hasText: 'Sent. A person will look at it and decide.' })).toBeVisible();
  await sheet.getByRole('button', { name: 'Hide this post' }).click();
  await expect(sheet.getByRole('button', { name: 'Post hidden' })).toBeDisabled();
  await sheet.getByRole('button', { name: 'Done' }).click();
  expect(await events(page)).toEqual(['report:violence', 'human-review', 'hide', 'close:gone']);
});

test('a report receipt opens with the original timestamp and follow-up actions', async ({ page }) => {
  await page.goto('/dev/preview/ReportSheet?variant=receipt&chrome=0');
  const sheet = page.getByRole('dialog', { name: 'Report post' });
  await expect(sheet.getByRole('heading', { name: 'This post doesn’t break the community guidelines' })).toBeVisible();
  await expect(sheet.locator('time')).toHaveAttribute('datetime', '2026-12-10T12:15:00Z');
  await expect(sheet.locator('.report-sheet-category')).toHaveCount(0);
  await expect(sheet.getByRole('button', { name: 'Hide this post' })).toBeEnabled();
  await expect(sheet.getByRole('button', { name: 'Block Rowan' })).toBeEnabled();
});

test('an expired report still opens its date and outcome with hide and block', async ({ page }) => {
  await preview(page, 'ReportSheet', 'expiredReceipt');
  const sheet = page.getByRole('dialog', { name: 'Report post' });
  await expect(sheet.getByRole('heading', { name: 'This post doesn’t break the community guidelines' })).toBeVisible();
  await expect(sheet.locator('time')).toHaveAttribute('datetime', '2026-04-15T12:15:00Z');
  await expect(sheet.locator('.report-sheet-category')).toHaveCount(0);
  await expect(sheet.getByRole('button', { name: 'Request human review' })).toHaveCount(0);
  await expect(sheet.getByRole('button', { name: 'Block Rowan' })).toBeEnabled();
  await sheet.getByRole('button', { name: 'Hide this post' }).click();
  await expect(sheet.getByRole('button', { name: 'Post hidden' })).toBeDisabled();
});

test('report sheet answers: removed, a person looks at it, and the stored answer', async ({ page }) => {
  await preview(page, 'ReportSheet', 'removes');
  const sheet = page.getByRole('dialog', { name: 'Report post' });
  await sheet.getByRole('button', { name: 'Spam or ads' }).click();
  await expect(sheet.getByRole('heading', { name: 'Removed — it breaks the community guidelines' })).toBeVisible();
  await expect(sheet.getByRole('button', { name: 'Hide this post' })).toHaveCount(0);
  await expect(sheet.getByRole('button', { name: 'Request human review' })).toBeVisible();
  await preview(page, 'ReportSheet', 'review');
  await page.getByRole('button', { name: 'Other' }).click();
  await expect(page.getByRole('heading', { name: 'We’ll have a person look at it' })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Request human review' })).toHaveCount(0);
  await preview(page, 'ReportSheet', 'stored');
  await expect(page.getByText('This post was checked before. This is the same answer.')).toBeVisible();
  await preview(page, 'ReportSheet', 'encrypted');
  await expect(page.getByText('This post is end-to-end encrypted.', { exact: false })).toBeVisible();
});

test('statement of reasons: what, why with the guideline section, automated, and the appeal', async ({ page }) => {
  await preview(page, 'StatementOfReasons');
  await listen(page);
  const section = page.getByRole('region', { name: 'Why this happened' });
  await expect(section).toContainText('Your post was removed. Only you can see it.');
  await expect(section).toContainText('Harassment or bullying. It looks like harassment or bullying of a person.');
  await expect(section).toContainText('This decision was made automatically by our moderation system.');
  await expect(section).toContainText('Tap Appeal and tell us why');
  await section.getByRole('link', { name: 'Read the guideline: Harassment or bullying' }).click();
  await expect(page.getByRole('dialog', { name: 'Community Guidelines' }).locator('#harassment-and-bullying')).toBeInViewport();
  await page.getByRole('button', { name: 'Close Community Guidelines' }).click();
  await section.getByRole('button', { name: 'Appeal' }).click();
  await expect(section.getByRole('status')).toHaveText('Appeal sent. A person will review it.');
  expect(await events(page)).toEqual(['appeal']);
  // A decided appeal says that a person decided it, and when (never who).
  await preview(page, 'StatementOfReasons', 'appealDecided');
  await expect(page.getByRole('region', { name: 'Why this happened' })).toContainText('A person reviewed your appeal on 7 December 2026 and kept the decision.');
  await expect(page.getByRole('button', { name: 'Appeal' })).toHaveCount(0);
  await preview(page, 'StatementOfReasons', 'suspended');
  await expect(page.getByRole('region', { name: 'Why this happened' })).toContainText('Your account is suspended.');
  await expect(page.getByRole('button', { name: 'Appeal' })).toHaveCount(0);
});

test('edit dialog: a blocked public edit shows the statement and keeps the dialog open', async ({ page }) => {
  await preview(page, 'PostEditDialog');
  const dialog = page.getByRole('dialog', { name: 'Edit post' });
  await expect(dialog.getByRole('button', { name: 'Save' })).toBeDisabled();
  await dialog.getByRole('textbox', { name: 'Post text' }).fill('Free followers, click this link');
  await dialog.getByRole('button', { name: 'Save' }).click();
  await expect(dialog.getByRole('status').filter({ hasText: 'Checking…' })).toBeVisible();
  await expect(dialog.getByRole('alert')).toContainText('Your edit wasn’t published. Your post shows the previous version.');
  await preview(page, 'PostEditDialog', 'held');
  await expect(page.getByText('Waiting for review. Your post shows the previous version')).toBeVisible();
});

test('edit dialog explains edit cutoffs and changes in meaning', async ({ page }) => {
  for (const [variant, message] of [
    ['expired', 'Posts can only be edited for 12 hours.'],
    ['engagementLocked', 'Editing closes after 5 likes or 3 comments.'],
    ['meaningChanged', 'Public edits must keep the original meaning.'],
  ]) {
    await preview(page, 'PostEditDialog', variant);
    const dialog = page.getByRole('dialog', { name: 'Edit post' });
    await dialog.getByRole('textbox', { name: 'Post text' }).fill('Meet for tea on Sunday.');
    await dialog.getByRole('button', { name: 'Save' }).click();
    await expect(dialog.getByRole('alert')).toHaveText(message);
  }
});

test('edit history shows prior versions to a reader in newest-first order', async ({ page }) => {
  await preview(page, 'PostCard', 'previousVersions');
  await page.getByRole('button', { name: 'Post options' }).click();
  await page.getByRole('menuitem', { name: 'Edit history' }).click();
  const dialog = page.getByRole('dialog', { name: 'Edit history' });
  await expect(dialog.getByRole('listitem')).toHaveCount(2);
  await expect(dialog.getByRole('listitem').first()).toContainText('Meet for tea on Saturday around noon.');
  await expect(dialog.getByRole('listitem').first()).toContainText('Kiez Café');
  await expect(dialog.getByRole('listitem').last()).toContainText('Meet for tea on Saturday.');
  await dialog.getByRole('button', { name: 'Done' }).click();
  await expect(dialog).toHaveCount(0);
});

test('a private share link shows only its edit history action', async ({ page }) => {
  await preview(page, 'PostCard', 'sharedHistory');
  await page.getByRole('button', { name: 'Post options' }).click();
  await expect(page.getByRole('menuitem')).toHaveText('Edit history');
  await page.getByRole('menuitem', { name: 'Edit history' }).click();
  const dialog = page.getByRole('dialog', { name: 'Edit history' });
  await expect(dialog.getByRole('listitem')).toHaveCount(2);
  await expect(dialog.getByRole('listitem').last()).toContainText('Meet for tea on Saturday.');
});

test('a guest can view edit history without report or edit actions', async ({ page }) => {
  await preview(page, 'PostCard', 'guestHistory');
  await page.getByRole('button', { name: 'Post options' }).click();
  await expect(page.getByRole('menuitem')).toHaveText('Edit history');
  await page.getByRole('menuitem', { name: 'Edit history' }).click();
  await expect(page.getByRole('dialog', { name: 'Edit history' }).getByRole('listitem')).toHaveCount(2);
});

test('post card: edited mark with the edit time, and the paid partnership label', async ({ page }) => {
  await preview(page, 'PostCard', 'editedPaid');
  const card = page.locator('article.post-card');
  await expect(card.locator('[data-edited]')).toHaveText('· edited');
  await expect(card.locator('[data-edited]')).toHaveAttribute('title', 'Edited 30 Nov 2026, 09:12');
  await expect(card.locator('[data-paid-partnership]')).toHaveText('Paid partnership');
  const author = await card.locator('.author strong').boundingBox();
  const label = await card.locator('[data-paid-partnership]').boundingBox();
  expect(label!.y).toBeGreaterThan(author!.y);
});

test('composer: a promotional public post asks the paid partnership question, a normal one does not', async ({ page }) => {
  await preview(page, 'PostComposer', 'promoDraft');
  const composer = page.getByRole('form', { name: 'Create a post' });
  await composer.getByRole('button', { name: 'Post', exact: true }).click();
  const question = composer.getByRole('region', { name: 'Is this a paid partnership or ad?' });
  await expect(question).toBeVisible();
  await expect(composer.getByRole('button', { name: 'Post', exact: true })).toHaveCount(0);
  await question.getByRole('button', { name: 'Yes, add the label' }).click();
  await expect(question).toHaveCount(0);
  await expect(composer.getByRole('textbox', { name: 'Your post' })).toHaveValue('');

  await preview(page, 'PostComposer', 'normalPublicDraft');
  await page.getByRole('button', { name: 'Post', exact: true }).click();
  await expect(page.getByRole('textbox', { name: 'Your post' })).toHaveValue('');
  await expect(page.getByRole('region', { name: 'Is this a paid partnership or ad?' })).toHaveCount(0);
});

test('composer: no strike information; only a restriction says when posting works again', async ({ page }) => {
  await preview(page, 'PostComposer', 'suspendedReview');
  await expect(page.locator('[data-standing]')).toHaveCount(0);
  const notice = page.locator('[data-suspended-notice]');
  await expect(notice).toContainText('You can post again once a person has reviewed it');
  await expect(notice).toContainText('Settings → Account and profile → Moderation status');
  await expect(notice).not.toContainText(/strike/i);
  await expect(page.getByRole('textbox', { name: 'Your post' })).toBeDisabled();
});

test('own hidden post: marked as reported and against the guidelines, with Appeal and never who reported', async ({ page }) => {
  await preview(page, 'PostCard', 'ownRemoved');
  const card = page.locator('article.post-card');
  await expect(card.locator('[data-hidden-notice]')).toHaveText('Hidden: this post was reported and breaks the community guidelines: Harassment or bullying');
  await expect(card.getByRole('region', { name: 'Why this happened' }).getByRole('button', { name: 'Appeal' })).toBeVisible();
  await expect(card).not.toContainText(/strike|reported by/i);
});

test('Settings → Moderation status: strikes with when they end and Appeal, the next step, hidden posts and the rules', async ({ page }) => {
  await preview(page, 'ModerationStatus');
  const status = page.locator('[data-component="ModerationStatus"]');
  const strikes = status.getByRole('list', { name: 'Active strikes' }).locator(':scope > li');
  await expect(strikes).toHaveCount(1);
  await expect(strikes.first()).toContainText('Harassment or bullying');
  await expect(strikes.first()).toContainText(/Counts until \d+ \w+ 20\d\d/);
  await expect(strikes.first()).toContainText('reported and breaks the guidelines');
  await expect(status.locator('[data-next-step]')).toContainText('A second strike within that time means 7 days without public posting');
  await expect(status.locator('[data-next-step]')).toContainText('it is not deleted');
  await expect(status.getByRole('list', { name: 'Hidden posts and comments' })).toContainText('A post of yours was hidden');
  await expect(status).toContainText('Three stopped posts within 7 days count as one strike');
  await strikes.first().getByRole('button', { name: 'Appeal' }).click();
  await expect(strikes.first().getByRole('status')).toHaveText('Appeal sent. A person will review it.');

  await preview(page, 'ModerationStatus', 'paused');
  await expect(page.getByRole('list', { name: 'Active strikes' }).locator(':scope > li')).toHaveCount(2);
  await expect(page.locator('[data-restriction]')).toContainText(/Public posting is paused until \d+ \w+ 20\d\d/);
  await expect(page.getByText('3 posts stopped before publishing within 7 days.')).toBeVisible();

  await preview(page, 'ModerationStatus', 'frozen');
  const freeze = page.locator('[data-freeze]');
  await expect(freeze.getByRole('heading', { name: 'Your account is frozen' })).toBeVisible();
  await expect(freeze).toContainText('You can ask once for a person to review this.');
  await expect(page.locator('[data-restriction]')).toHaveCount(0);
  await expect(page.getByRole('list', { name: 'Active strikes' }).getByRole('button', { name: 'Appeal' })).toHaveCount(0);
  await freeze.getByRole('button', { name: 'This is wrong' }).click();
  await freeze.getByLabel('Why is this wrong? (optional)').fill('It is a film quote.');
  await freeze.getByRole('button', { name: 'Ask a person to review it' }).click();
  await expect(freeze.getByRole('status')).toHaveText('You asked for a review. A person will look at it.');
  await expect(freeze.getByRole('button')).toHaveCount(0);

  await preview(page, 'ModerationStatus', 'none');
  await expect(page.locator('[data-no-strikes]')).toHaveText('No active strikes.');
  await expect(page.locator('[data-restriction]')).toHaveCount(0);
});
