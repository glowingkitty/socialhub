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
  await tab(page, 'Chats');
  await expect(chat).toBeVisible();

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
  await page.locator('.app-shell > .grid-fab').click();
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
