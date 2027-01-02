import { expect, test } from '@playwright/test';

const open = (component: string, theme: string, variant = '') => `/dev/preview/${component}?chrome=0&design=refined&theme=${theme}${variant && `&variant=${variant}`}`;

for (const theme of ['dark', 'light']) {
  test(`a limit says the free way first, then Plus, in ${theme}`, async ({ page }, info) => {
    await page.goto(open('LimitSheet', theme));
    const sheet = page.getByRole('dialog');
    await expect(sheet).toHaveAccessibleName('Six people is a big group');
    await expect(sheet.getByText('Guests start groups with up to 5 people.')).toBeVisible();
    const [free, plus] = [sheet.getByRole('button', { name: /Start with 5/ }), sheet.getByRole('button', { name: 'Sign up for Plus' })];
    expect((await free.boundingBox())!.y).toBeLessThan((await plus.boundingBox())!.y);
    await expect(sheet.getByText('€3 a month, stop any time')).toBeVisible();
    await expect(sheet.getByRole('button', { name: 'Not now' })).toBeInViewport({ ratio: 1 });
    await page.screenshot({ path: `test-results/limits/${info.project.name}-${theme}-group.png` });
  });
}

test('the sheet comes only with one person too many, and keeps who was chosen', async ({ page }) => {
  await page.goto(open('NewGroupDialog', 'dark', 'guest'));
  const people = page.getByRole('checkbox');
  await expect(page.getByRole('checkbox', { checked: true })).toHaveCount(4);
  const sheet = page.getByRole('dialog', { name: 'Six people is a big group' });
  await expect(sheet).toHaveCount(0);
  await page.getByRole('searchbox').fill('a'); // everybody, not only recent chats
  await people.and(page.getByRole('checkbox', { checked: false })).first().click();
  await expect(sheet).toBeVisible();
  // Room above the title, like everywhere else.
  const [box, title] = [await sheet.boundingBox(), await sheet.getByRole('heading').boundingBox()];
  expect(title!.y - box!.y).toBeGreaterThan(14);
  await page.screenshot({ path: `test-results/limits/${test.info().project.name}-over-group.png` });
  await sheet.getByRole('button', { name: /Start with 5/ }).click();
  await expect(sheet).toHaveCount(0);
  await page.getByRole('searchbox').fill('');
  await expect(page.getByRole('checkbox', { checked: true })).toHaveCount(4);
});
