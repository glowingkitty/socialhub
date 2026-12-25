import { viewButton } from '../helpers';
import { expect, test, type Page } from '@playwright/test';

async function tab(page: Page, name: string) {
  await page.getByRole('navigation', { name: 'Main navigation' }).getByRole('link', { name, exact: true }).click();
}

test('returning to Chats keeps its conversation, scroll position and unsent draft', async ({ page }) => {
  const wide = page.viewportSize()!.width >= 900;
  await page.goto('/#chats');
  await page.getByRole('button', { name: /^Open conversation with Friday Makers/ }).click();
  const chat = page.getByRole('region', { name: 'Conversation with Friday Makers' });
  const messages = chat.getByRole('log', { name: 'Messages' });
  const draft = chat.getByRole('textbox', { name: 'Message', exact: true });
  const text = 'I can bring the spare lamp.';
  await draft.fill(text);
  await draft.blur();
  await expect.poll(() => messages.evaluate(el => el.scrollHeight - el.clientHeight)).toBeGreaterThan(40);
  await messages.evaluate(el => { el.scrollTop = 24; });
  await expect.poll(() => messages.evaluate(el => el.scrollTop)).toBe(24);

  await tab(page, 'Posts');
  if (wide) await expect(chat).toBeVisible();
  else await expect(chat).toHaveCount(0);
  // Opening a different pane on Posts also unmounts the chat on a wide viewport.
  await page.getByRole('button', { name: 'Your profile', exact: true }).click();
  await expect(page.getByRole('region', { name: 'Profile details' })).toBeVisible();

  // An unread update that arrives while Posts is open must not move this reading position.
  await page.evaluate(async () => {
    const { demo } = await import('/src/lib/demo.ts' as string) as typeof import('../../src/lib/demo');
    demo.conversations.find(chat => chat.id === 'makers')!.unread = 1;
  });
  await tab(page, 'Chats');
  await expect(draft).toHaveValue(text);
  await expect(messages.locator('.chat-unread-divider')).toHaveCount(1);
  await expect.poll(() => messages.evaluate(el => el.scrollTop)).toBe(24);
  await expect(messages.getByText(text, { exact: true })).toHaveCount(0);
  if (wide) await tab(page, 'Events');
  await page.keyboard.press('Escape');
  await expect(chat).toHaveCount(0);
  await expect(page).toHaveURL(wide ? /#events$/ : /#chats$/);
  await tab(page, 'Posts');
  await expect(page.getByRole('region', { name: 'Profile details' })).toBeVisible();
  await page.keyboard.press('Escape');
  await expect(page.locator('#context-pane')).toHaveCount(0);
  await tab(page, 'Chats');
  await expect(page.locator('#context-pane')).toHaveCount(0);
});

test('each tab restores its own detail and Back stays on the current tab', async ({ page }) => {
  await page.goto('/#people');
  const pane = page.locator('#context-pane');
  await page.getByRole('button', { name: "View Marco's profile", exact: true }).first().click();
  await expect(pane).toContainText('Marco');
  const profile = new URL(page.url()).searchParams.get('panel');
  await tab(page, 'Events');
  await page.getByRole('button', { name: /^View 40C3: Chaos Communication Congress/ }).click();
  await expect(pane.getByRole('heading', { name: /40C3/ })).toBeVisible();
  const event = new URL(page.url()).searchParams.get('panel');
  await tab(page, 'Posts');
  await viewButton(page, 'grid').click();
  await page.locator('#main-content .section-list .post-grid-tile').first().click();
  await page.getByRole('button', { name: 'View post', exact: true }).click();
  await expect(pane.locator('.post-detail .post-card')).toBeVisible();
  const post = new URL(page.url()).searchParams.get('panel');

  for (const [name, detail] of [['People', profile], ['Events', event], ['Posts', post], ['Events', event]]) {
    await tab(page, name!);
    expect(new URL(page.url()).searchParams.get('panel')).toBe(detail);
    await expect(pane).toBeVisible();
  }
  await pane.getByRole('button', { name: /^back to events$/i }).click();
  await expect(pane).toHaveCount(0);
  await expect(page).toHaveURL(/#events$/);
  await tab(page, 'People');
  expect(new URL(page.url()).searchParams.get('panel')).toBe(profile);
});


const rootTabs = [
  { tab: 'People', hash: 'people', panel: 'profile:marco' },
  { tab: 'Posts', hash: 'posts', panel: 'post:craft-night' },
  { tab: 'Events', hash: 'events', panel: 'event:crafting' },
  { tab: 'Spaces', hash: 'communities', panel: 'space:xhain' },
  { tab: 'Chats', hash: 'chats', panel: 'chat:makers' },
] as const;

for (const { tab: name, hash, panel } of rootTabs) {
  test(`reselecting ${name} closes the detail stack, then scrolls its root to the top`, async ({ page }) => {
    await page.goto(`/?palette=orchid&panel=${panel}&from=profile:lena#${hash}`);
    const pane = page.locator('#context-pane');
    await expect(pane).toBeVisible();
    await tab(page, name);
    await expect(pane).toHaveCount(0);
    await expect(page).toHaveURL(`/?palette=orchid#${hash}`);

    if (name === 'Chats') {
      // The demo only has four chats. Seed enough rows to scroll even on a wide viewport.
      await page.evaluate(async () => {
        const { demo } = await import('/src/lib/demo.ts' as string) as typeof import('../../src/lib/demo');
        const chat = demo.conversations[0];
        demo.conversations.push(...Array.from({ length: 20 }, (_, i) => ({
          ...chat, id: `reselect-chat-${i}`, title: `Test conversation ${i + 1}`,
        })));
      });
    }
    await expect.poll(() => page.evaluate(() => document.documentElement.scrollHeight - innerHeight)).toBeGreaterThan(100);
    await page.evaluate(() => window.scrollTo({ top: 350, behavior: 'instant' }));
    await expect.poll(() => page.evaluate(() => window.scrollY)).toBeGreaterThan(100);
    await tab(page, name);
    await expect.poll(() => page.evaluate(() => window.scrollY)).toBe(0);
    await expect(pane).toHaveCount(0);
  });
}

for (const { tab: name, hash } of rootTabs.filter(({ tab }) => tab !== 'Chats')) {
  test(`reselecting ${name} returns its expanded map to the default view`, async ({ page }) => {
    await page.goto(`/#${hash}`);
    const toggle = viewButton(page, 'map');
    await toggle.click();
    await expect(page.getByRole('button', { name: 'Zoom in', exact: true })).toBeVisible();
    await tab(page, name);
    await expect(page.getByRole('button', { name: 'Zoom in', exact: true })).toHaveCount(0);
    await expect(toggle).toHaveAccessibleName('Show map');
  });
}

test('reselecting a wide tab clears its borrowed pane without closing the source tab', async ({ page }) => {
  test.skip(page.viewportSize()!.width < 900, 'A narrow tab does not borrow a pane.');
  await page.goto('/?panel=chat:makers#chats');
  const pane = page.locator('#context-pane');
  await tab(page, 'Posts');
  await expect(pane.getByRole('log')).toBeVisible();
  await tab(page, 'Posts');
  await expect(pane).toHaveCount(0);
  await tab(page, 'Chats');
  await expect(pane.getByRole('log')).toBeVisible();
});
