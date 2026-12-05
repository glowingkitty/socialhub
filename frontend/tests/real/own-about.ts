import { expect, type Page } from '@playwright/test';

/** Open your own profile's About me (no Edit profile sheet since 5 Dec 2026). */
export async function openOwnAbout(page: Page) {
  const details = page.getByRole('region', { name: 'Profile details' });
  if (!(await details.isVisible().catch(() => false))) await page.getByRole('button', { name: 'Your profile', exact: true }).click();
  await page.getByRole('tab', { name: 'About me', exact: true }).first().click();
}

/**
 * Pick the version of your own About me (one switch at the top since 5 Dec 2026): `met` for
 * people you've met, `public` for everyone. Guests have no switch.
 */
export async function showAudience(page: Page, audience: 'met' | 'public') {
  const tab = page.getByTestId(`about-audience-${audience}`);
  if (await tab.count()) {
    await tab.click();
    await expect(tab).toHaveAttribute('aria-selected', 'true');
  }
}

/**
 * Edit one in-place About me field (`about-private`, `about-public`, `city-private`,
 * `city-public`, `name-private`, `name-public`) and wait for "Saved".
 */
export async function editAbout(page: Page, field: string, value: string, timeout = 30_000) {
  await showAudience(page, field.endsWith('-public') ? 'public' : 'met');
  const box = page.getByTestId(field);
  await box.getByRole('button').first().click();
  await box.locator('input, textarea').fill(value);
  await box.getByRole('button', { name: /^Save/ }).click();
  await expect(box.getByRole('status')).toContainText('Saved', { timeout });
}
