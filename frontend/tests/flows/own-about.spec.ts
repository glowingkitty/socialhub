import { test, expect } from '@playwright/test';

// Your own profile in the browser-local demo (owner request, 5 Dec 2026): no Edit profile button;
// About me is edited in place: ways to reach you (add, open), the text and home city with a
// placeholder when empty, a checkmark when saved, kept across a reload, and the name. One audience
// switch at the top picks the version for people you've met or for everyone; the explanation
// shows once and the fields have no repeated captions (owner correction, 5 Dec 2026). Real
// accounts and encryption: tests/real/own-about.spec.ts. Native: OwnAboutUITests.

test('own About me: no Edit profile button, fields edited in place and kept', async ({ page }) => {
  await page.goto('/profile');
  const details = page.getByRole('main');
  await expect(details.getByRole('tab', { name: 'About me', exact: true })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Edit profile', exact: true })).toHaveCount(0);
  await page.getByRole('tab', { name: 'About me', exact: true }).click();
  // The odd "From · @handle" line is gone from your own About me.
  await expect(page.getByText(/· @/)).toHaveCount(0);

  // One switch, the explanation once; only the selected version's fields, without captions.
  const met = page.getByTestId('about-audience-met');
  const everyone = page.getByTestId('about-audience-public');
  const note = page.getByTestId('about-audience-note');
  await expect(met).toHaveAttribute('aria-selected', 'true');
  await expect(note).toHaveText('End-to-end encrypted. Only people you’ve met can read it.');
  await expect(page.getByTestId('about-public')).toHaveCount(0);
  await expect(page.getByTestId('city-public')).toHaveCount(0);
  await expect(page.locator('.about-field-label')).toHaveCount(0);
  await expect(page.locator('.about-field-hint')).toHaveCount(0);
  await everyone.click();
  await expect(note).toHaveText('Shown on your public profile. Checked against the community guidelines.');
  await expect(page.getByTestId('about-private')).toHaveCount(0);
  await expect(page.getByTestId('about-public').getByRole('button').first()).toBeVisible();
  await expect(page.getByTestId('city-public')).toBeVisible();
  await met.click();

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

  // Ways to reach me: a private one (WhatsApp) for people you've met; on the Everyone version
  // Telegram, added public, and the private one shown to everyone too, then hidden again.
  const ways = page.getByRole('region', { name: 'Shared with people who scan your QR' });
  await ways.getByRole('button', { name: 'Add a way to reach you' }).click();
  await ways.getByRole('combobox', { name: 'Type' }).selectOption('whatsapp');
  await ways.getByRole('textbox', { name: 'WhatsApp' }).fill('+49 151 2345678');
  await ways.getByRole('button', { name: 'Save' }).click();
  await expect(ways.getByRole('link', { name: /^Open WhatsApp/ })).toBeVisible();
  await everyone.click();
  await expect(ways.getByRole('link', { name: /^Open WhatsApp/ })).toHaveCount(0);
  await ways.getByRole('button', { name: 'Add a way to reach you' }).click();
  await ways.getByRole('combobox', { name: 'Type' }).selectOption('telegram');
  await ways.getByRole('textbox', { name: 'Telegram' }).fill('demo_me');
  await ways.getByRole('button', { name: 'Save' }).click();
  await expect(ways.getByRole('link', { name: /^Open Telegram/ })).toHaveAttribute('href', /t\.me\/demo_me/);
  await ways.getByRole('button', { name: 'Add a way to reach you' }).click();
  await ways.getByRole('button', { name: /^Show WhatsApp .* to everyone$/ }).click();
  await expect(ways.getByRole('link', { name: /^Open WhatsApp/ })).toBeVisible();
  await ways.getByRole('button', { name: 'Edit', exact: true }).click();
  await ways.getByRole('button', { name: /^Hide WhatsApp .* from everyone$/ }).click();
  await expect(ways.getByRole('button', { name: /WhatsApp/ })).toHaveCount(0);
  await ways.getByRole('button', { name: 'Done', exact: true }).click();
  await met.click();
  await expect(ways.getByRole('link', { name: /^Open Telegram .*public$/ })).toBeVisible();
  await expect(ways.getByRole('link', { name: /^Open WhatsApp .*\d$/ })).toBeVisible();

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

test('a name that arrives after the field was opened is shown, and leaving the field keeps it', async ({ page }) => {
  await page.goto('/profile');
  await page.getByRole('tab', { name: 'About me', exact: true }).click();
  const setName = (name: string) => page.evaluate(async (value) => {
    const { demo } = await import('/src/lib/demo.ts' as string) as typeof import('../../src/lib/demo');
    demo.me.privateName = value;
  }, name);
  const field = page.getByTestId('name-private');
  const leave = () => page.getByRole('heading', { name: 'Home city' }).click();

  // The private profile still loads: the field opens empty, then the name comes in.
  await setName('');
  await field.getByRole('button').click();
  await expect(field.getByRole('textbox')).toHaveValue('');
  await setName('Robin Example');
  await expect(field.getByRole('textbox')).toHaveValue('Robin Example');
  await leave();
  await expect(field.getByRole('button')).toHaveText('Robin Example');

  // What the person has typed meanwhile is never replaced, and is saved.
  await setName('');
  await field.getByRole('button').click();
  await field.getByRole('textbox').fill('Robin Typed');
  await setName('Robin Example');
  await expect(field.getByRole('textbox')).toHaveValue('Robin Typed');
  await leave();
  await expect(field.getByRole('button')).toHaveText('Robin Typed');
});
