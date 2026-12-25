import { expect, test } from '@playwright/test';

// Marco, 30 Nov 2026: in an open chat, "‹ Chats", the avatar and name (left-aligned, right next to
// the back link) and the call button sit on one line, vertically centred.
for (const chat of [/^Open conversation with Christopher/, /^Open conversation with Friday Makers, group/])
  test(`chat header on one line, the person next to the back link (${chat.source.includes('Friday') ? 'group' : 'one-to-one'})`, async ({ page }) => {
    await page.goto('/#chats');
    await page.getByRole('button', { name: chat }).first().click();
    await page.getByRole('log', { name: 'Messages' }).waitFor();
    const header = page.locator('.chat-header').last();
    const box = async (selector: string) => (await header.locator(selector).first().boundingBox())!;
    const back = await box('.back-chat');
    const avatar = await box('.partner > img, .partner > span:first-child');
    const name = await box('.partner > strong, .partner-text');
    const centre = (b: { y: number; height: number }) => b.y + b.height / 2;
    expect(Math.abs(centre(back) - centre(avatar))).toBeLessThanOrEqual(2);
    expect(Math.abs(centre(name) - centre(avatar))).toBeLessThanOrEqual(2);
    const partner = header.locator('.partner');
    const group = chat.source.includes('Friday');
    await expect(partner.locator('strong')).toHaveText(group ? 'Friday Makers' : 'Christopher');
    // Rough last seen under the name: one-to-one chats with someone met in person only.
    await expect(header.getByTestId('chat-last-seen')).toHaveCount(group ? 0 : 1);
    await expect(header.getByRole('button', { name: 'Chat info' })).toBeVisible();
    await expect(header.locator('.chat-call:not(.chat-more)')).toBeVisible();
    // Left-aligned: the avatar starts right after the back link, not towards the middle.
    expect(avatar.x - (back.x + back.width)).toBeGreaterThan(0);
    expect(avatar.x - (back.x + back.width)).toBeLessThanOrEqual(24);
    // Voice and video call buttons, when there are any, on the same line.
    for (const call of await header.locator('.chat-call').all())
      expect(Math.abs(centre((await call.boundingBox())!) - centre(avatar))).toBeLessThanOrEqual(2);
    if (!group) {
      await expect(partner).toHaveAccessibleName('Christopher');
      await partner.locator('img').click();
      const profile = page.getByRole('region', { name: 'Profile details' });
      await expect(profile.getByRole('button', { name: /^You met (at|here).*xHain Hack & Makespace/ })).toBeVisible();
    }
  });
