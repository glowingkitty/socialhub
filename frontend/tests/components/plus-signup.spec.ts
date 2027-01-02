import { expect, test } from '@playwright/test';

const open = (component: string, variant: string, theme: string) => `/dev/preview/${component}?chrome=0&design=refined&theme=${theme}&variant=${variant}`;

for (const theme of ['dark', 'light']) {
  test(`"You have Plus" and the ways around payment in ${theme}`, async ({ page }, info) => {
    for (const variant of ['', 'empty', 'opening', 'stopped', 'unconfirmed']) {
      await page.goto(open('PlusSignupSheet', variant, theme));
      const sheet = page.getByRole('dialog');
      await expect(sheet).toBeVisible();
      if (!variant) {
        await expect(sheet).toHaveAccessibleName('You have Plus');
        for (const text of ['Everything you had is still here.', '3 people', '2 chats', '1 note', 'Your other devices: just log in there with your email', '€3 a month, stop any time']) await expect(sheet.getByText(text, { exact: true })).toBeVisible();
      }
      if (variant === 'empty') await expect(sheet.getByRole('listitem')).toHaveCount(1);
      // Paid but not confirmed yet: no way to pay a second time.
      if (variant === 'unconfirmed') await expect(sheet.getByRole('button', { name: 'Go to payment' })).toHaveCount(0);
      for (const button of await sheet.locator('.keep-safe-actions button').all()) await expect(button).toBeInViewport({ ratio: 1 });
      expect(await sheet.evaluate((node) => node.scrollWidth - node.clientWidth)).toBeLessThanOrEqual(0);
      await page.screenshot({ path: `test-results/plus-signup/${info.project.name}-${theme}-${variant || 'done'}.png` });
    }
  });

  test(`the email page says what the email is for in ${theme}`, async ({ page }, info) => {
    await page.goto(open('AccountLoginPreview', 'plus', theme));
    for (const text of ['Only for logging in and for receipts', 'You pay in the next step. Nothing is charged before that.']) await expect(page.getByText(text)).toBeVisible();
    await expect(page.getByRole('textbox')).toHaveCount(1);
    await page.screenshot({ path: `test-results/plus-signup/${info.project.name}-${theme}-email.png` });
  });
}
