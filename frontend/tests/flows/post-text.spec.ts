import { expect, test, type Locator, type Page } from '@playwright/test';
import { revealPost } from '../helpers';
import { inNewLook } from '../refined';
import { profileView } from '../post-views';

/**
 * Post text is always shown in full (owner, 24 Dec 2026): a long text with links and hashtags above a
 * photo never scrolls inside its card and is never cut, in the feed, on a profile and on the post
 * page. Apple twin: apple/SocialHubUITests/PostTextUITests.swift.
 */
const ID = 'repair-cafe-update';
const LAST = '#lastword';
const LONG = `${Array.from({ length: 420 }, (_, index) => `w${index}`).join(' ')} https://example.org/a/rather/long/path/to/the/repair-notes #repaircafe #berlin ${LAST}`;

/** The demo post gets a long text before the app reads it. */
async function longText(page: Page) {
  let changed = false;
  await page.route(/\/src\/lib\/fixtures\.ts/, async (route) => {
    const response = await route.fetch();
    const body = await response.text();
    const next = body.replace(new RegExp(`(id:\\s*["']${ID}["'],\\s*authorId:\\s*["']christopher["'],\\s*text:\\s*)(["'])[\\s\\S]*?\\2(,\\s*time:)`),
      (_all, start: string, _quote: string, end: string) => { changed = true; return start + JSON.stringify(LONG) + end; });
    await route.fulfill({ response, body: next });
  });
  return () => expect(changed, 'the long text is in use').toBe(true);
}

async function expectWholeText(card: Locator) {
  const text = card.locator('.post-text');
  await expect(text).toContainText(LAST);
  await expect(card.getByRole('button', { name: /^Show (more|less)$/ })).toHaveCount(0);
  const state = await text.evaluate((node, last) => {
    const style = getComputedStyle(node);
    const walker = document.createTreeWalker(node, NodeFilter.SHOW_TEXT);
    let end: DOMRect | undefined;
    for (let item = walker.nextNode(); item; item = walker.nextNode()) {
      const at = item.textContent!.lastIndexOf(last);
      if (at < 0) continue;
      const range = document.createRange();
      range.setStart(item, at);
      range.setEnd(item, at + last.length);
      end = range.getBoundingClientRect();
    }
    const card = node.closest('.post-card')!.getBoundingClientRect();
    const box = node.getBoundingClientRect();
    return { overflow: style.overflowY, hidden: node.scrollHeight - node.clientHeight, lastInText: !!end && end.bottom <= box.bottom + 1,
      textInCard: box.bottom <= card.bottom + 1, height: box.height, media: node.closest('.post-card')!.querySelector('.media-button')?.getBoundingClientRect().height ?? 0 };
  }, LAST);
  expect(state.overflow, 'no scroll area inside the card').toBe('visible');
  expect(state.hidden, 'nothing hidden below').toBeLessThanOrEqual(1);
  expect(state.lastInText, 'the last word is inside the text').toBe(true);
  expect(state.textInCard, 'the card is as tall as its text').toBe(true);
  expect(state.height).toBeGreaterThan(400);
  return state;
}

test('a long text with links and hashtags above a photo shows in full in the feed', async ({ page }) => {
  const used = await longText(page);
  await page.goto('/#posts');
  const card = (await revealPost(page, ID)).locator('.post-card');
  used();
  expect((await expectWholeText(card)).media, 'the photo keeps its size').toBeGreaterThan(150);
  await card.locator('.post-text').scrollIntoViewIfNeeded();
});

test('the same text shows in full on the profile', async ({ page }) => {
  const used = await longText(page);
  await page.goto('/?panel=profile:christopher&person=christopher#people');
  const profile = page.locator('.profile-page');
  await profile.getByRole('tab', { name: 'Posts' }).click();
  const list = profile.getByRole('button', { name: 'Show list' });
  if (await inNewLook(page)) await profileView(profile.getByRole('group', { name: 'Profile post views' }), 'Show list');
  else if (await list.count()) await list.click();
  const card = profile.locator(`[data-post-id="${ID}"] .post-card`);
  await card.scrollIntoViewIfNeeded();
  used();
  expect((await expectWholeText(card)).media).toBeGreaterThan(150);
});
