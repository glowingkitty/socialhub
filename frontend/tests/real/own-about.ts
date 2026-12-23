import { expect, type Page } from '@playwright/test';

/** Open your own profile's About me (no Edit profile sheet since 5 Dec 2026). */
export async function openOwnAbout(page: Page) {
  const details = page.getByRole('region', { name: 'Profile details' });
  const yourProfile = page.getByRole('button', { name: 'Your profile', exact: true });
  // After a reload the open profile comes back from the URL a moment later; until then neither
  // shows, and while it is open the "Your profile" button is hidden.
  await expect(details.or(yourProfile).first()).toBeVisible({ timeout: 30_000 });
  if (!(await details.isVisible())) await yourProfile.click();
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
