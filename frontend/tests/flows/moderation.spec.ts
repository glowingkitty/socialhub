import { expect, test, type Page } from '@playwright/test';
import * as fixtures from '../../src/lib/fixtures';
import { revealPost } from '../helpers';

// Reports with an immediate answer, editing, comments, statements of reasons and paid
// partnership in the fixture demo (lib/demo-moderation.ts stands in for the server's check; the
// live path is tests/real/moderation.spec.ts and crates/socialhub-server/tests/moderation_rules.rs).
test.use({ locale: 'en-US', timezoneId: 'UTC' });

const KEY = 'socialhub-ui-demo-v1';
const MODERATION = 'socialhub-demo-moderation-v1';
const now = () => new Date().toISOString();

/** Seed the demo once per test (a reload keeps what the test changed). */
async function seed(page: Page, posts: object[], moderation?: object) {
  const data = { ...fixtures, schemaVersion: 5, posts: [...posts, ...fixtures.posts] };
  await page.addInitScript(([data, moderation, KEY, MODERATION]) => {
    if (sessionStorage.getItem('seeded')) return;
    sessionStorage.setItem('seeded', '1');
    localStorage.setItem(KEY as string, JSON.stringify(data));
    if (moderation) localStorage.setItem(MODERATION as string, JSON.stringify(moderation));
  }, [data, moderation ?? null, KEY, MODERATION] as const);
}

const spam = { id: 'seed-spam', authorId: 'lena', audience: 'public', text: 'Limited offer: buy now and get free followers today.', time: 'Just now', createdAt: now(), likes: 0, liked: false, comments: [] };
const own = {
  id: 'seed-own', authorId: 'me', audience: 'public', text: 'Sardines with lemon tonight.', time: 'Just now', createdAt: now(), likes: 0, liked: false,
  comments: [
    { id: 'c-lena', author: 'Lena', authorId: 'lena', text: 'Lemon zest helps, see https://example.org/zest' },
    { id: 'c-rowan', author: 'Rowan', authorId: 'rowan', text: 'My recipe: example.org/toast', metAuthor: false },
  ],
};

async function report(page: Page, id: string) {
  const card = await revealPost(page, id);
  await card.getByRole('button', { name: 'Post options' }).click();
  await page.getByRole('menuitem', { name: 'Report post' }).click();
  const sheet = page.getByRole('dialog', { name: 'Report post' });
  await expect(sheet).toBeVisible();
  return { card, sheet };
}

test('report sheet: six categories, picking one sends it, and the answer comes at once both ways', async ({ page }) => {
  await seed(page, [spam]);
  await page.goto('/#posts');
  const { sheet } = await report(page, 'seed-spam');
  await expect(sheet.locator('.report-sheet-category')).toHaveText(['Harassment', 'Hate', 'Violence', 'Sexual content', 'Spam or ads', 'Other']);
  await expect(sheet.getByRole('button', { name: 'Send report' })).toHaveCount(0);
  await sheet.getByRole('button', { name: 'Spam or ads' }).click();
  await expect(sheet.getByRole('status').filter({ hasText: 'Checking…' })).toBeVisible();
  await expect(sheet.getByRole('heading', { name: 'Removed — it breaks the community guidelines' })).toBeVisible();
  await expect(sheet.getByRole('button', { name: 'Request human review' })).toBeVisible();
  await expect(sheet.getByRole('button', { name: 'Block Lena' })).toBeVisible();
  await sheet.getByRole('button', { name: 'Done' }).click();
  await expect(page.locator('[data-post-id="seed-spam"]')).toHaveCount(0);

  // A normal post: it stays up; the reporter can still ask for a person and hide it.
  const second = await report(page, 'drawing');
  await second.sheet.getByRole('button', { name: 'Harassment' }).click();
  await expect(second.sheet.getByRole('heading', { name: 'This post doesn’t break the community guidelines' })).toBeVisible();
  await second.sheet.getByRole('button', { name: 'Request human review' }).click();
  await expect(second.sheet.getByRole('status').filter({ hasText: 'Sent. A person will look at it' })).toBeVisible();
  await expect(second.sheet.getByRole('button', { name: 'Human review requested' })).toBeDisabled();
  await second.sheet.getByRole('button', { name: 'Close' }).click();
  // Not hidden: reporting the same version again gives the stored answer.
  const again = await report(page, 'drawing');
  await again.sheet.getByRole('button', { name: 'Hate' }).click();
  await expect(again.sheet.getByRole('heading', { name: 'This post doesn’t break the community guidelines' })).toBeVisible();
  await expect(again.sheet.getByText('This post was checked before. This is the same answer.')).toBeVisible();
  await again.sheet.getByRole('button', { name: 'Hide this post' }).click();
  await expect(again.sheet.getByRole('button', { name: 'Post hidden' })).toBeDisabled();
  await again.sheet.getByRole('button', { name: 'Done' }).click();
  await expect(page.locator('[data-post-id="drawing"]')).toHaveCount(0);
});

test('blocking the author from the report sheet hides their posts', async ({ page }) => {
  await page.goto('/#posts');
  const { sheet } = await report(page, 'garden');
  await sheet.getByRole('button', { name: 'Other' }).click();
  await expect(sheet.getByRole('heading', { name: 'We’ll have a person look at it' })).toBeVisible();
  await sheet.getByRole('button', { name: 'Block Amina' }).click();
  await expect(sheet.getByText('You won’t see posts or comments from Amina anymore.')).toBeVisible();
  await sheet.getByRole('button', { name: 'Block', exact: true }).click();
  await expect(sheet.getByRole('status').filter({ hasText: 'Amina is blocked.' })).toBeVisible();
  await sheet.getByRole('button', { name: 'Done' }).click();
  await expect(page.locator('[data-post-id="garden"]')).toHaveCount(0);
  await expect(page.locator('[data-post-id="garden-notes"]')).toHaveCount(0);
  await page.reload();
  await expect(page.locator('[data-post-id]').first()).toBeAttached();
  await expect(page.locator('[data-post-id="garden-notes"]')).toHaveCount(0);
});

test('editing: an edited mark, and a blocked public edit keeps the old text with the statement of reasons', async ({ page }) => {
  await seed(page, [own]);
  await page.goto('/#posts');
  const pin = page.locator('#main-content [data-pinned-post]');
  await expect(pin).toContainText('Sardines with lemon tonight.');
  await pin.getByRole('button', { name: 'Post options' }).click();
  await page.getByRole('menuitem', { name: 'Edit post' }).click();
  const dialog = page.getByRole('dialog', { name: 'Edit post' });
  await dialog.getByRole('textbox', { name: 'Post text' }).fill('Buy now: limited offer on sardines!');
  await dialog.getByRole('button', { name: 'Save' }).click();
  await expect(dialog.getByRole('status').filter({ hasText: 'Checking…' })).toBeVisible();
  const reasons = dialog.getByRole('region', { name: 'Why this happened' });
  await expect(reasons).toContainText('Your edit wasn’t published. Your post shows the previous version.');
  await expect(reasons).toContainText('Spam or ads.');
  await expect(reasons).toContainText('This decision was made automatically');
  await expect(reasons.getByRole('link', { name: 'Read the guideline: Spam or ads' })).toBeVisible();
  await reasons.getByRole('button', { name: 'Appeal' }).click();
  await expect(reasons.getByRole('status').filter({ hasText: 'Appeal sent. A person will review it.' })).toBeVisible();
  await dialog.getByRole('button', { name: 'Cancel' }).click();
  await expect(pin).toContainText('Sardines with lemon tonight.');
  await expect(pin).not.toContainText('Buy now');
  await expect(pin.locator('[data-edited]')).toHaveCount(0);

  await pin.getByRole('button', { name: 'Post options' }).click();
  await page.getByRole('menuitem', { name: 'Edit post' }).click();
  await dialog.getByRole('textbox', { name: 'Post text' }).fill('Sardines with lemon and parsley tonight.');
  await dialog.getByRole('button', { name: 'Save' }).click();
  await expect(dialog).toHaveCount(0);
  await expect(pin).toContainText('Sardines with lemon and parsley tonight.');
  await expect(pin.locator('[data-edited]')).toHaveText('· edited');
  await expect(pin.locator('[data-edited]')).toHaveAttribute('title', /^Edited \d+ \w+ 20\d\d/);
  // The strike from the blocked edit is listed in the composer with its statement.
  await page.reload();
  const standing = page.locator('[data-standing]');
  await expect(standing).toContainText('1 active strike on your account');
  await standing.locator('summary').click();
  await expect(standing.getByRole('region', { name: 'Why this happened' })).toContainText('Spam or ads · counts until');
  await expect(standing).toContainText('You appealed. A person is reviewing it.');
});

test('comments: the post author deletes any comment, links from people who have not met them stay plain, public comments are checked first', async ({ page }) => {
  await seed(page, [own]);
  await page.goto('/#posts');
  const pin = page.locator('#main-content [data-pinned-post]');
  await pin.locator('[data-post-action="comments"]').click();
  const comments = pin.getByRole('region', { name: 'Comments' });
  await expect(comments.getByRole('link', { name: 'https://example.org/zest' })).toHaveAttribute('href', 'https://example.org/zest');
  await expect(comments.getByText('example.org/toast')).toBeVisible();
  await expect(comments.getByRole('link', { name: 'example.org/toast' })).toHaveCount(0);

  await comments.getByRole('button', { name: 'Comment options: Rowan' }).click();
  await expect(page.getByRole('menuitem', { name: 'Report comment' })).toBeVisible();
  await page.getByRole('menuitem', { name: 'Delete comment' }).click();
  await page.getByRole('dialog', { name: 'Delete comment' }).getByRole('button', { name: 'Delete comment' }).click();
  await expect(comments.getByText('example.org/toast')).toHaveCount(0);
  await expect(comments.getByRole('heading', { name: 'Comments · 1' })).toBeVisible();

  await comments.getByRole('textbox', { name: 'Add a comment' }).fill('Thanks, trying it tonight.');
  await comments.getByRole('button', { name: 'Post', exact: true }).click();
  await expect(comments.locator('[data-comment-status="pending"]')).toContainText('Checking…');
  await expect(comments.locator('[data-comment-id]').filter({ hasText: 'Thanks, trying it tonight.' })).toBeVisible();
  await expect(comments.locator('[data-comment-status="pending"]')).toHaveCount(0);

  await comments.getByRole('textbox', { name: 'Add a comment' }).fill('Check out my shop for more sardines');
  await comments.getByRole('button', { name: 'Post', exact: true }).click();
  const blocked = comments.locator('[data-comment-status="blocked"]');
  await expect(blocked).toContainText('Your comment wasn’t published. Only you can see it.');
  await expect(blocked).toContainText('Spam or ads.');
  await blocked.getByRole('button', { name: 'Dismiss' }).click();
  await expect(blocked).toHaveCount(0);
});

test('reporting a comment gets the same immediate answer', async ({ page }) => {
  await page.goto('/#posts');
  const card = await revealPost(page, 'craft-night');
  await card.locator('[data-post-action="comments"]').click();
  await card.getByRole('button', { name: 'Comment options: Lena' }).click();
  await expect(page.getByRole('menuitem', { name: 'Delete comment' })).toHaveCount(0);
  await page.getByRole('menuitem', { name: 'Report comment' }).click();
  const sheet = page.getByRole('dialog', { name: 'Report comment' });
  await sheet.getByRole('button', { name: 'Harassment' }).click();
  await expect(sheet.getByRole('heading', { name: 'This comment doesn’t break the community guidelines' })).toBeVisible();
  await sheet.getByRole('button', { name: 'Hide this comment' }).click();
  await sheet.getByRole('button', { name: 'Done' }).click();
  await expect(card.getByText('Already looking forward to the next one!')).toHaveCount(0);
});

test('statement of reasons on a removed post, with an appeal; suspended account notice', async ({ page }) => {
  const removed = {
    ...own, id: 'seed-removed', audience: 'met', text: 'A post someone reported.', comments: [], status: 'restricted',
    statement: { decision: 'removed', category: 'harassment', reason: 'It looks like harassment or bullying of a person.', guideline: '/legal/guidelines#harassment', automated: true,
      automated_note: 'This decision was made automatically by our moderation system. A person reviews it if you appeal.',
      appeal: { route: '/posts/seed-removed/appeal', how: 'Tap Appeal and tell us why you think this is a mistake. A person will review it.' } },
  };
  const day = 86_400_000;
  const strike = (i: number) => ({ id: `s${i}`, post_id: `p${i}`, category: 'spam', reason: 'It looks like ad spam.', created_at: new Date(Date.now() - i * day).toISOString(), expires_at: new Date(Date.now() + (30 - i) * day).toISOString(), appeal: null });
  await seed(page, [removed], { answers: {}, reviews: [], strikes: [strike(0), strike(1), strike(2)] });
  await page.goto('/#posts');
  const pin = page.locator('#main-content [data-pinned-post]');
  const reasons = pin.getByRole('region', { name: 'Why this happened' });
  await expect(reasons).toContainText('Your post was removed. Only you can see it.');
  await expect(reasons).toContainText('Harassment or bullying.');
  await expect(reasons).toContainText('This decision was made automatically');
  await reasons.getByRole('link', { name: 'Read the guideline: Harassment or bullying' }).click();
  const guidelines = page.getByRole('dialog', { name: 'Community Guidelines' });
  await expect(guidelines.locator('#harassment-and-bullying')).toHaveAttribute('data-highlight', '');
  await guidelines.getByRole('button', { name: 'Close Community Guidelines' }).click();
  await reasons.getByRole('button', { name: 'Appeal' }).click();
  await expect(reasons.getByRole('status')).toHaveText('Appeal sent. A person will review it.');
  await expect(reasons).toContainText('You appealed. A person is reviewing it.');

  const notice = page.locator('[data-suspended-notice]');
  await expect(notice).toContainText('Your account is suspended until a person has reviewed it.');
  await expect(notice).toContainText('you can still read posts and chat');
  await expect(page.getByRole('textbox', { name: 'Your post' })).toBeDisabled();
});

test('paid partnership: the author marks and unmarks a post; the label shows under the author', async ({ page }) => {
  await seed(page, [own]);
  await page.goto('/#posts');
  const pin = page.locator('#main-content [data-pinned-post]');
  await expect(pin.locator('[data-paid-partnership]')).toHaveCount(0);
  await pin.getByRole('button', { name: 'Post options' }).click();
  await page.getByRole('menuitem', { name: 'Mark as paid partnership' }).click();
  await expect(pin.locator('[data-paid-partnership]')).toHaveText('Paid partnership');
  await pin.getByRole('button', { name: 'Post options' }).click();
  await page.getByRole('menuitem', { name: 'Remove paid partnership label' }).click();
  await expect(pin.locator('[data-paid-partnership]')).toHaveCount(0);
});
