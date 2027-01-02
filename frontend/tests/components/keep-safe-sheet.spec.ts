import { expect, test } from '@playwright/test';

for (const theme of ['dark', 'light']) for (const variant of ['', 'copy', 'long']) {
  test(`the keep-safe sheet ${variant || 'as guests see it now'} in ${theme}`, async ({ page }, info) => {
    await page.goto(`/dev/preview/KeepSafeSheet?chrome=0&design=refined&theme=${theme}&variant=${variant}`);
    const sheet = page.getByRole('dialog');
    if (!variant) await expect(sheet).toHaveAccessibleName('Keep Lena, Ravi, and Elif safe');
    await expect(sheet).toContainText('They’re only on this device');
    await expect(sheet.getByRole('button', { name: 'Save a copy myself, for free' })).toHaveCount(variant === 'copy' ? 1 : 0);
    for (const name of ['Sign up for Plus', 'Not now']) await expect(sheet.getByRole('button', { name })).toBeInViewport({ ratio: 1 });
    expect(await sheet.evaluate((node) => node.scrollWidth - node.clientWidth)).toBeLessThanOrEqual(0);
    await page.screenshot({ path: `test-results/keep-safe/${info.project.name}-${theme}-${variant || 'now'}.png` });
  });
}
