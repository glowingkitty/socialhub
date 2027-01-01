import { expect, test } from '@playwright/test';

// Settings → Plan with the new plans on (`VITE_SOCIALHUB_GUEST_PLUS=1`, src/lib/guest-plus.ts) and off.
const on = process.env.VITE_SOCIALHUB_GUEST_PLUS === '1';
test.use({ timezoneId: 'UTC' });

async function plan(page: import('@playwright/test').Page, demo: string) {
  await page.goto(`/people?design=refined&theme=dark&demo-plan=${demo}&settings=plan`);
  const settings = page.locator('[data-settings-page="plan"]');
  await expect(settings).toBeAttached();
  return settings;
}

test('whoever pays for nothing sees Guest against Plus, only with the switch on', async ({ page }, info) => {
  const settings = await plan(page, 'free');
  const title = settings.getByText('Never lose your people');
  if (!on) {
    await expect(settings.locator('section.plans')).toBeVisible();
    await expect(title).toHaveCount(0);
    return;
  }
  const overview = page.getByRole('dialog', { name: 'Never lose your people' });
  await expect(overview.getByRole('button', { name: 'Sign up for Plus' })).toBeVisible();
  await expect(settings.locator('section.plans')).toHaveCount(0);
  await page.screenshot({ path: `test-results/plans-overview/settings-${info.project.name}.png` });
  await overview.getByText('Compare everything').scrollIntoViewIfNeeded();
  await page.screenshot({ path: `test-results/plans-overview/settings-${info.project.name}-scrolled.png` });
  // Back, by button or key, returns to the Settings menu.
  for (const leave of [() => overview.getByRole('button', { name: 'Back' }).click(), () => page.keyboard.press('Escape')]) {
    await leave();
    await expect(overview).toHaveCount(0);
    await page.locator('[data-settings-group="plan"] button').click();
    await expect(overview).toBeVisible();
  }
  if (info.project.name === 'phone') await overview.getByRole('radio', { name: 'Guest' }).click();
  await overview.getByRole('button', { name: 'Go on as a guest' }).click();
  await expect(page.locator('.refined-settings')).toHaveCount(0);
});

test('whoever has Plus keeps the plan page', async ({ page }) => {
  const settings = await plan(page, 'promo');
  await expect(settings.locator('section.plans')).toBeVisible();
  await expect(settings.getByRole('heading', { name: 'Never lose your people' })).toHaveCount(0);
});
