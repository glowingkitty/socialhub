import { expect, test } from '@playwright/test';

// Empty Events/Spaces lists (owner request, 5 Dec 2026): "match your search" only with an active
// search; the map never shows a "No matching places" message.
for (const [hash, kind] of [['events', 'events'], ['spaces', 'communities']] as const) {
  test(`${kind}: a search without results says so and the map stays silent`, async ({ page }) => {
    await page.goto(`/#${hash}`);
    await expect(page.locator('.gathering').first()).toBeVisible();
    await page.getByRole('button', { name: 'Search and filter', exact: true }).first().click();
    const filter = page.getByRole('dialog', { name: `Filter ${kind}` });
    await filter.getByRole('textbox', { name: `Search ${kind}` }).fill('zzqx no such place');
    await filter.getByRole('button', { name: 'Show results' }).click();
    await expect(page.getByText(`No ${kind} match your search.`)).toBeVisible();
    await expect(page.getByText('No matching places')).toHaveCount(0);
    await expect(page.getByText(`There are no ${kind} yet.`)).toHaveCount(0);
  });
}
