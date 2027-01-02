import { expect, test } from '@playwright/test';

const open = (component: string, theme: string) => `/dev/preview/${component}?chrome=0&design=refined&theme=${theme}`;

for (const theme of ['dark', 'light']) {
  test(`when Plus ends: keep it, or one device goes on and nothing is deleted, in ${theme}`, async ({ page }, info) => {
    const shot = (name: string) => page.screenshot({ path: `test-results/plus-ended/${info.project.name}-${theme}-${name}.png` });
    await page.goto(open('PlusEndedSheet', theme));
    const sheet = page.getByRole('dialog');
    await expect(sheet).toHaveAccessibleName('Plus has ended');
    await expect(sheet.getByRole('button', { name: 'Keep Plus' })).toBeVisible();
    await expect(sheet.getByRole('listitem')).toHaveCount(3);
    await shot('choose');
    // Choosing another device says what happens before anything does; bringing chats over only makes sense here.
    await sheet.getByRole('button', { name: /^Mac/ }).click();
    await expect(sheet).toHaveAccessibleName('Go on with Mac?');
    await expect(sheet.getByText(/Nothing on them is deleted/)).toBeVisible();
    await expect(sheet.getByRole('button', { name: 'Bring my older chats here first' })).toHaveCount(0);
    await sheet.getByRole('button', { name: 'Back' }).click();
    await sheet.getByRole('button', { name: /^iPhone/ }).click();
    await expect(sheet.getByRole('button', { name: 'Bring my older chats here first' })).toBeVisible();
    await shot('confirm');
    expect(await sheet.evaluate((node) => node.scrollWidth - node.clientWidth)).toBeLessThanOrEqual(0);
  });

  test(`whoever never had Plus reads nothing about an end in ${theme}`, async ({ page }, info) => {
    await page.goto(open('OneDevice', theme));
    const sheet = page.getByRole('dialog');
    await expect(sheet).toHaveAccessibleName('Guests use one device');
    await expect(sheet.getByRole('button', { name: 'Sign up for Plus' })).toBeVisible();
    await expect(sheet.getByText(/ended|Keep Plus/)).toHaveCount(0);
    await page.screenshot({ path: `test-results/plus-ended/${info.project.name}-${theme}-never.png` });
  });

  test(`a paused device says everything is still there in ${theme}`, async ({ page }, info) => {
    await page.goto(open('DevicePaused', theme));
    await expect(page.getByRole('heading', { name: 'You’re using SocialHub on another device' })).toBeVisible();
    for (const name of ['Sign up for Plus', 'Use this device instead', 'Get my newer chats here first']) await expect(page.getByRole('button', { name })).toBeInViewport({ ratio: 1 });
    await page.screenshot({ path: `test-results/plus-ended/${info.project.name}-${theme}-paused.png` });
  });
}
