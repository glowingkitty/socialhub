import { expect, test } from '@playwright/test';

// Interested (docs/specs/events-projects.md "Interested and who sees it") in the browser-local demo:
// none → Interested ↔ Going → leave, the people-you-met line, and who sees it.
test('interested and going replace each other and leave clears both', async ({ page }) => {
  await page.goto('/?panel=event:crafting#events');
  await expect(page.getByRole('heading', { name: 'Neurodivergent Crafting Night', exact: true })).toBeVisible();
  await expect(page.getByText(/you met are interested · \d+ going/)).toBeVisible();
  const pane = page.getByRole('region', { name: 'Event details', exact: true });
  const star = pane.getByRole('button', { name: 'Interested', exact: true });
  await expect(star).toHaveAttribute('aria-pressed', 'false');
  await star.click();
  await expect(star).toHaveAttribute('aria-pressed', 'true');
  await pane.getByRole('button', { name: /^Join event/ }).click();
  await expect(star).toHaveAttribute('aria-pressed', 'false');
  await expect(pane.getByRole('button', { name: /Leave event/ })).toBeVisible();
  await star.click();
  await expect(star).toHaveAttribute('aria-pressed', 'true');
  await expect(pane.getByRole('button', { name: /^Join event/ })).toBeVisible();
  await star.click();
  await expect(star).toHaveAttribute('aria-pressed', 'false');
});

test('who sees my events defaults to people I met and is kept', async ({ page }) => {
  await page.goto('/profile');
  await page.getByRole('tab', { name: 'About me', exact: true }).click();
  const group = page.getByRole('region', { name: 'Who sees which events I’m going to or interested in' });
  const select = group.getByRole('combobox');
  await expect(select).toHaveValue('met');
  await select.selectOption('close');
  await page.reload();
  await page.getByRole('tab', { name: 'About me', exact: true }).click();
  await expect(group.getByRole('combobox')).toHaveValue('close');
});
