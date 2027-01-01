import type { Page } from '@playwright/test';
import { expect, openRefined, test } from '../refined';
import { events, healthy, listen } from '../helpers';
import { closeSettings, openSettings } from '../refined-settings';

// Lockdown mode (docs/specs/lockdown.md LD-1, LD-3, LD-12, LD-18 to LD-20), the screens Marco
// approved on 25 Dec 2026.
const TILES = ['Not in search', 'Likes without your name', 'No places saved', 'Hidden from other guests', 'Not in projects', 'Own code'];
const sheet = (page: Page, name: string) => page.getByRole('dialog', { name, exact: true });

async function turnOn(page: Page) {
  const menu = await openSettings(page, 'Privacy');
  await menu.getByTestId('lockdown-setting').click();
  await sheet(page, 'Lockdown mode').getByRole('button', { name: 'Turn on' }).click();
  await sheet(page, 'Places you saved').getByRole('button', { name: 'Continue' }).click();
  await sheet(page, 'Choose a PIN').getByRole('button', { name: 'Cancel' }).click();
  await expect(menu.getByTestId('lockdown-setting')).toContainText('On');
  await closeSettings(page);
}

test('the sheet: shield, six tiles, one main button, the limits behind the info button', async ({ page }) => {
  await openRefined(page, 'LockdownSheet');
  await listen(page);
  const intro = sheet(page, 'Lockdown mode');
  await expect(intro.locator('[data-art="shield"]')).toBeVisible();
  await expect(intro.getByText('For anyone whose safety depends on it')).toBeVisible();
  await expect(intro.getByRole('listitem')).toHaveText(TILES);
  await expect(intro.getByText('Update the app on all your devices')).toBeVisible();
  await intro.getByRole('button', { name: 'What it can’t do' }).click();
  const limits = sheet(page, 'What it can’t do');
  await expect(limits.getByRole('listitem')).toHaveText(['Remove what others already saved', 'Protect your phone while it’s unlocked', 'Hide your IP address and settings from our server']);
  await limits.getByRole('button', { name: 'Got it' }).click();
  await intro.getByRole('button', { name: 'Turn on' }).click();
  await expect.poll(() => events(page)).toEqual(['confirm:keep']);
  await healthy(page);
});

test('Privacy starts with Lockdown mode: places are asked about, Delete asks again, off changes nothing until confirmed (LD-3)', async ({ page }) => {
  await page.goto('/');
  const menu = await openSettings(page, 'Privacy');
  const row = menu.getByTestId('lockdown-setting');
  await expect(menu.getByRole('group', { name: 'Privacy', exact: true }).locator('.settings-row').first()).toHaveAttribute('data-testid', 'lockdown-setting');
  await expect(row).toContainText('Lockdown mode');
  await expect(row).toContainText('Off');
  await row.click();
  await sheet(page, 'Lockdown mode').getByRole('button', { name: 'Turn on' }).click();
  const places = sheet(page, 'Places you saved');
  await expect(places.getByRole('radio')).toHaveText(['Keep', 'City only', 'Delete']);
  await expect(places.getByRole('radio', { name: 'Keep' })).toBeChecked();
  await places.getByRole('radio', { name: 'Keep' }).press('ArrowRight');
  await expect(places.getByRole('radio', { name: 'City only' })).toBeChecked();
  await places.getByRole('radio', { name: 'Delete' }).click();
  await places.getByRole('button', { name: 'Continue' }).click();
  const confirm = sheet(page, 'Delete all places?');
  await expect(confirm.getByText('You can’t get them back')).toBeVisible();
  await confirm.getByRole('button', { name: 'Back' }).click();
  await expect(places.getByRole('radio', { name: 'Delete' })).toBeChecked();
  await places.getByRole('button', { name: 'Continue' }).click();
  await confirm.getByRole('button', { name: 'Delete' }).click();
  // Its own code (LD-12) is offered at once; "Cancel" keeps lockdown on without one.
  const pin = sheet(page, 'Choose a PIN');
  await expect(pin.getByText('SocialHub asks for its own code each time it opens.')).toBeVisible();
  await pin.getByRole('button', { name: 'Cancel' }).click();
  await expect(row).toContainText('On');

  await row.click();
  await expect(sheet(page, 'Lockdown is on').getByRole('listitem')).toHaveText(TILES);
  await sheet(page, 'Lockdown is on').getByRole('button', { name: 'Turn off' }).click();
  const off = sheet(page, 'Turn off lockdown?');
  await expect(off.getByText('People can find you again')).toBeVisible();
  await off.getByRole('button', { name: 'Close' }).click();
  await expect(row).toContainText('On');
  await row.click();
  await sheet(page, 'Lockdown is on').getByRole('button', { name: 'Turn off' }).click();
  await off.getByRole('button', { name: 'Turn off' }).click();
  await expect(row).toContainText('Off');
  await expect(page.getByText(/Lockdown is off\. Add a photo of your face/)).toBeVisible();
});

test('own code: SocialHub asks for it at every open (LD-12)', async ({ page }) => {
  await page.goto('/');
  const menu = await openSettings(page, 'Privacy');
  await menu.getByTestId('lockdown-setting').click();
  await sheet(page, 'Lockdown mode').getByRole('button', { name: 'Turn on' }).click();
  await sheet(page, 'Places you saved').getByRole('button', { name: 'Continue' }).click();
  const pin = sheet(page, 'Choose a PIN');
  await pin.getByLabel('PIN', { exact: true }).fill('246810');
  await pin.getByLabel('Repeat PIN').fill('246811');
  await pin.getByRole('button', { name: 'Turn on' }).click();
  await expect(pin.getByRole('alert')).toBeVisible();
  await pin.getByLabel('Repeat PIN').fill('246810');
  await pin.getByRole('button', { name: 'Turn on' }).click();
  await expect(pin).toHaveCount(0);
  await page.evaluate(() => (globalThis as { __shFlush?: () => Promise<void> }).__shFlush?.());
  await page.reload();
  const lock = page.locator('[data-component="AppLockScreen"]');
  await expect(lock).toBeVisible();
  await lock.locator('input').fill('246810');
  await lock.locator('input').press('Enter');
  await expect(lock).toHaveCount(0);
});

test('public posts: no like and no comment, with the reason; encrypted posts work as usual (LD-18, LD-19)', async ({ page }) => {
  await page.goto('/');
  await turnOn(page);
  await page.goto('/#posts');
  const card = (audience: string) => page.locator(`#main-content [data-component="PostCard"]:has(.post-audience-icon[data-audience="${audience}"]):has([data-post-action="like"][aria-pressed="false"]:enabled)`).first();
  const open = card('public');
  await expect(open).toBeVisible();
  const like = open.locator('[data-post-action="like"]');
  await like.click();
  const no = sheet(page, 'Not in lockdown mode');
  await expect(no.getByText('Likes on public posts aren’t anonymous')).toBeVisible();
  await no.getByRole('button', { name: 'Got it' }).click();
  await expect(no).toHaveCount(0);
  await expect(like).toHaveAttribute('aria-pressed', 'false');
  await open.locator('[data-post-action="comments"]').click();
  await open.getByRole('button', { name: 'Add a comment' }).click();
  await expect(no.getByText('Public comments show your username')).toBeVisible();
  await no.getByRole('button', { name: 'Close' }).click();
  await expect(open.locator('.comment-form')).toHaveCount(0);

  const sealed = card('met');
  const id = await sealed.getAttribute('data-post-id');
  await sealed.locator('[data-post-action="like"]').click();
  await expect(no).toHaveCount(0);
  if (id) await expect(page.locator(`#main-content [data-post-id="${id}"] [data-post-action="like"]`).first()).toHaveAttribute('aria-pressed', 'true');
});

for (const [variant, why] of [['', 'Joining a project shows it on your profile'], ['picture', 'The person would see who liked it'], ['post', 'Public posts show your username'], ['request', 'Message requests show your username']] as const)
  test(`"Not in lockdown mode" says why: ${why} (LD-20)`, async ({ page }) => {
    await openRefined(page, 'LockdownNotice', variant);
    await listen(page);
    await expect(sheet(page, 'Not in lockdown mode').getByText(why)).toBeVisible();
    await sheet(page, 'Not in lockdown mode').getByRole('button', { name: 'Got it' }).click();
    await expect.poll(() => events(page)).toEqual(['close']);
  });

test('German fits: no text in the sheets is cut off', async ({ page }) => {
  await page.addInitScript(() => localStorage.setItem('socialhub-language', 'de'));
  await openRefined(page, 'LockdownSheet', 'settings');
  const dialog = page.locator('[data-component="LockdownSheet"]');
  await expect(dialog).toBeVisible();
  const wide = () => dialog.evaluate((node) => [...node.querySelectorAll('*')].filter((child) => child.scrollWidth > child.clientWidth + 1 && getComputedStyle(child).display !== 'inline' && child.clientWidth > 0 && !child.closest('svg')).map((child) => child.className));
  await expect.poll(wide).toEqual([]);
});

test.describe('no place on its own (LD-5)', () => {
  test.use({ timezoneId: 'Europe/Berlin' });
  test('a joined event that is on now is neither on the code screen, in the code nor in a new contact', async ({ page }) => {
    // The sample "Neurodivergent Crafting Night" runs Fri, Oct 23, 18:00–21:00.
    await page.clock.setFixedTime(new Date('2026-10-23T18:30:00+02:00'));
    const codeNames = () => page.evaluate(async () => {
      const path = '/src/lib/met-context.ts';
      const { ownCodeMet, resolveMetDefault } = await import(/* @vite-ignore */ path);
      return { own: await ownCodeMet(), contact: (await resolveMetDefault())?.place.name ?? null, scanned: (await resolveMetDefault('e.crafting', true))?.place.name ?? null };
    });
    await page.goto('/?panel=event:crafting#events');
    await page.evaluate(async () => {
      const path = '/src/lib/demo.ts';
      const { demo, saveDemo } = await import(/* @vite-ignore */ path);
      demo.events.find((event: { id: string }) => event.id === 'crafting').going = true;
      saveDemo();
      // Sealed before the next page load.
      await (globalThis as unknown as { __shFlush: () => Promise<void> }).__shFlush();
    });
    await page.goto('/?panel=share#people');
    await expect(page.getByTestId('share-meeting')).toContainText('Neurodivergent Crafting Night');
    expect(await codeNames()).toEqual({ own: { met: 'e.crafting', picked: false }, contact: 'Neurodivergent Crafting Night', scanned: 'Neurodivergent Crafting Night' });

    await page.goto('/');
    await turnOn(page);
    await page.goto('/?panel=share#people');
    await expect(page.locator('[data-component="ShareLook"]')).toBeVisible();
    await expect(page.getByTestId('share-meeting')).toHaveCount(0);
    // Still joined, so it's lockdown that leaves it out.
    expect(await page.evaluate(async () => {
      const path = '/src/lib/demo.ts';
      return (await import(/* @vite-ignore */ path)).demo.events.find((event: { id: string }) => event.id === 'crafting').going;
    })).toBe(true);
    expect(await codeNames()).toEqual({ own: { met: null, picked: false }, contact: null, scanned: null });
    await healthy(page);
  });
});
