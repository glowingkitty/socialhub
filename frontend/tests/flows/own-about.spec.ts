import { test, expect } from '@playwright/test';

// Your own profile in the browser-local demo (owner request, 5 Dec 2026): no Edit profile button;
// About me is edited in place: ways to reach you (add, open), the text and home city with a
// placeholder when empty, a checkmark when saved, kept across a reload, and the name. Real
// accounts and encryption: tests/real/own-about.spec.ts. Native: OwnAboutUITests.

test('own About me: no Edit profile button, fields edited in place and kept', async ({ page }) => {
  await page.goto('/profile');
  const details = page.getByRole('main');
  await expect(details.getByRole('tab', { name: 'About me', exact: true })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Edit profile', exact: true })).toHaveCount(0);
  await page.getByRole('tab', { name: 'About me', exact: true }).click();
  // The odd "From · @handle" line is gone from your own About me.
  await expect(page.getByText(/· @/)).toHaveCount(0);

  // Text: edit in place, Esc cancels, the ✓ button saves with "Saved".
  const about = page.getByTestId('about-private');
  await about.getByRole('button').click();
  await about.getByRole('textbox').fill('Not this');
  await about.getByRole('textbox').press('Escape');
  await expect(about.getByRole('textbox')).toHaveCount(0);
  await about.getByRole('button').click();
  await about.getByRole('textbox').fill('');
  await about.getByRole('button', { name: /^Save/ }).click();
  await expect(about.getByRole('button').first()).toHaveText('Write something about yourself');
  await about.getByRole('button').click();
  await about.getByRole('textbox').fill('Line one\nLine two');
  await expect(about.getByText('17/1000')).toBeVisible();
  await about.getByRole('button', { name: /^Save/ }).click();
  await expect(about.getByRole('status')).toContainText('Saved');

  // Home city (leaving the field saves it).
  const city = page.getByTestId('city-private');
  await city.getByRole('button').click();
  await city.getByRole('combobox').fill('Leipzig');
  await page.getByRole('heading', { name: 'Home city' }).click();
  await expect(city.getByRole('status')).toContainText('Saved');

  // Ways to reach me: add Telegram; the circle opens its link.
  const ways = page.getByRole('region', { name: 'Shared with people who scan your QR' });
  await ways.getByRole('button', { name: 'Add a way to reach you' }).click();
  await ways.getByRole('combobox', { name: 'Type' }).selectOption('telegram');
  await ways.getByRole('textbox', { name: 'Telegram' }).fill('demo_me');
  await ways.getByRole('checkbox', { name: 'Show to everyone on my public profile' }).check();
  await ways.getByRole('button', { name: 'Save' }).click();
  await expect(ways.getByRole('link', { name: /^Open Telegram .*public$/ })).toHaveAttribute('href', /t\.me\/demo_me/);

  // The header name opens the name field.
  await page.getByRole('tab', { name: 'Posts', exact: true }).click();
  await details.getByRole('button', { name: /Edit your name$/ }).click();
  const name = page.getByTestId('name-private');
  await expect(name.getByRole('textbox')).toBeFocused();
  await name.getByRole('textbox').fill('Alex Rivers');
  await name.getByRole('textbox').press('Enter');
  await expect(name.getByRole('status')).toContainText('Saved');

  await page.reload();
  await page.getByRole('tab', { name: 'About me', exact: true }).click();
  await expect(page.getByTestId('about-private').getByRole('button').first()).toHaveText('Line one\nLine two');
  await expect(page.getByTestId('city-private').getByRole('button').first()).toHaveText('Leipzig');
  await expect(page.getByRole('heading', { level: 1 })).toContainText('Alex Rivers');
  await expect(page.getByRole('region', { name: 'Shared with people who scan your QR' }).getByRole('link', { name: /^Open Telegram/ })).toBeVisible();

  // The public view shows the public parts only.
  await page.goto('/profile?view=public');
  await page.getByRole('tab', { name: 'About me', exact: true }).click();
  await expect(page.getByTestId('about-private')).toHaveCount(0);
  await expect(page.getByRole('link', { name: /^Open Telegram/ })).toBeVisible();
});

test('profile Events and Projects: own and other empty texts, the shared floating +', async ({ page }) => {
  await page.goto('/profile');
  await page.getByRole('tab', { name: 'Projects', exact: true }).click();
  const add = page.getByRole('button', { name: 'Create project' });
  await expect(add).toHaveClass(/add-fab/);
  await expect(add).toHaveClass(/sc-appshell/);
  await page.getByRole('tab', { name: 'Events', exact: true }).click();
  await expect(page.getByRole('button', { name: 'Create event' })).toHaveClass(/add-fab/);
  await expect(page.getByText(/match your search/)).toHaveCount(0);
});
