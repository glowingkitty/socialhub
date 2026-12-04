import { expect, test, type Browser, type Page } from '@playwright/test';
import { account, skipProfilePhotos, startSignUp } from './backend';
import { openSettings } from '../settings';

// The public People directory and message requests against the real server, in three signed-up
// browsers and a signed-out visitor (docs/specs/message-requests.md): every public profile is
// listed for everyone after your own circles, nearest public city first; a signed-up user writes
// an end-to-end encrypted first message; the recipient declines silently, undoes it in Settings
// and accepts it into a normal chat that starts with that message.

const PUBLIC_FIELDS = ['background_crop', 'background_version', 'city', 'distance_km', 'id', 'message_requests', 'name', 'photo_version', 'signing_public_key', 'username'];

function wiretap(page: Page, wire: string[]) {
  page.on('request', (request) => {
    let body = '';
    try { body = request.postData() ?? ''; } catch { body = ''; }
    wire.push(`${request.url()} ${body}`);
  });
}

async function person(browser: Browser, label: string, wire?: string[]) {
  const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
  if (wire) wiretap(page, wire);
  const a = account(label);
  await startSignUp(page, a);
  await skipProfilePhotos(page, a.username);
  return { page, a };
}

/** Edit profile → public display name and city. */
async function publicProfile(page: Page, name: string, city: string) {
  await page.getByRole('button', { name: 'Your profile', exact: true }).click();
  await page.getByRole('region', { name: 'Profile details' }).getByRole('button', { name: 'Edit profile' }).click();
  const sheet = page.getByRole('dialog', { name: 'Edit profile' });
  await sheet.getByLabel('Public display name').fill(name);
  await sheet.getByLabel('Public city').fill(city);
  await sheet.getByRole('button', { name: 'Save public profile' }).click();
  await expect(sheet.locator('.public-profile-form [role=status]')).toHaveText('Saved.', { timeout: 30_000 });
  await sheet.getByRole('button', { name: 'Close edit profile' }).click();
}

async function privacy(page: Page) {
  const menu = await openSettings(page, 'Privacy and security');
  return menu.getByRole('group', { name: 'Message requests and People' });
}

async function people(page: Page) {
  await page.goto('/#people');
  await expect(page.getByRole('status').filter({ hasText: 'Opening SocialHub' })).toHaveCount(0, { timeout: 30_000 });
}
const cardNames = (page: Page) => page.locator('.profile-card').evaluateAll((cards) => cards.map((card) => card.getAttribute('aria-label') ?? ''));

test('People lists public profiles by city distance; message requests: guest blocked, send, decline silently, undo, accept into an encrypted chat', async ({ page, browser }) => {
  test.setTimeout(480_000);
  const suffix = Math.random().toString(36).slice(2, 6).replace(/[0-9]/g, 'q');
  const roName = `Ro ${suffix}`, faName = `Fa ${suffix}`, seName = `Se ${suffix}`;
  const text = `Hi ${suffix}! Saw your pottery post. Fancy a coffee?`;
  const wire: string[] = [];

  // Recipient in Aarhus; Fa in Lisbon with message requests off.
  await startSignUp(page, account('mrro'));
  await skipProfilePhotos(page, roName);
  await publicProfile(page, roName, 'Aarhus');
  const fa = await person(browser, 'mrfa');
  await publicProfile(fa.page, faName, 'Lisbon');
  const faSettings = await privacy(fa.page);
  await faSettings.getByRole('checkbox', { name: 'Allow message requests from people you haven’t met' }).uncheck();
  await expect(faSettings.getByRole('status')).toHaveText('Saved.');

  // A signed-out visitor sees both real profiles before any dummy, and only public fields.
  const visitor = await browser.newPage({ viewport: { width: 390, height: 844 } });
  const listing = visitor.waitForResponse((response) => response.url().includes('/public/people?') && response.ok());
  await people(visitor);
  const page1 = await (await listing).json() as { people: Record<string, unknown>[] };
  for (const entry of page1.people) expect(Object.keys(entry).sort()).toEqual(PUBLIC_FIELDS);
  const ro = visitor.getByRole('button', { name: `View ${roName}'s profile` });
  await expect(ro).toBeVisible({ timeout: 30_000 });
  const visitorCards = await cardNames(visitor);
  const firstDummy = visitorCards.findIndex((name) => name.endsWith('dummy profile'));
  const roAt = visitorCards.findIndex((name) => name.startsWith(`View ${roName}'s`));
  expect(firstDummy === -1 || roAt < firstDummy).toBe(true);
  await ro.click();
  // The same profile screen as contacts and your own (no separate page), with public data only:
  // the header, Message in the action row, no "We've met" for a stranger.
  const guestProfile = visitor.getByRole('region', { name: 'Profile details' });
  await expect(guestProfile.getByRole('heading', { name: roName }).first()).toBeVisible();
  await expect(guestProfile.locator('.profile-header')).toBeVisible();
  await expect(guestProfile.getByText('Lives in Aarhus')).toBeVisible();
  await expect(guestProfile.getByRole('button', { name: /We’ve met/ })).toHaveCount(0);
  await expect(visitor.getByRole('navigation', { name: 'Main navigation' })).toBeVisible();
  await guestProfile.getByRole('button', { name: 'Message', exact: true }).click();
  await expect(visitor.getByText('Sign up to send message requests.')).toBeVisible();
  await expect(visitor.getByRole('dialog', { name: 'SocialHub account' })).toBeVisible();
  await visitor.close();

  // The sender in Copenhagen: Aarhus (about 160 km) comes before Lisbon, both before dummies.
  const se = await person(browser, 'mrse', wire);
  await publicProfile(se.page, seName, 'Copenhagen');
  await people(se.page);
  await expect(se.page.getByRole('button', { name: `View ${faName}'s profile` })).toBeVisible({ timeout: 30_000 });
  const seCards = await cardNames(se.page);
  const roIndex = seCards.findIndex((name) => name.startsWith(`View ${roName}'s`));
  const faIndex = seCards.findIndex((name) => name.startsWith(`View ${faName}'s`));
  expect(roIndex).toBeGreaterThanOrEqual(0);
  expect(roIndex).toBeLessThan(faIndex);
  const dummyIndex = seCards.findIndex((name) => name.endsWith('dummy profile'));
  expect(dummyIndex === -1 || faIndex < dummyIndex).toBe(true);

  // Fa takes no requests: no Message button.
  await se.page.getByRole('button', { name: `View ${faName}'s profile` }).click();
  const faProfile = se.page.getByRole('region', { name: 'Profile details' });
  await expect(faProfile.getByRole('heading', { name: faName }).first()).toBeVisible();
  await expect(faProfile.getByRole('button', { name: 'Message', exact: true })).toHaveCount(0);
  await expect(faProfile.getByRole('button', { name: /We’ve met/ })).toHaveCount(0);
  await se.page.keyboard.press('Escape');

  // Ro: write the first message.
  await se.page.getByRole('button', { name: `View ${roName}'s profile` }).click();
  const roProfile = se.page.getByRole('region', { name: 'Profile details' });
  await roProfile.getByRole('button', { name: 'Message', exact: true }).click();
  const sheet = se.page.getByRole('dialog', { name: `Message ${roName}` });
  await sheet.getByLabel('First message').fill(text);
  await expect(sheet.getByText(`${[...text].length}/500`)).toBeVisible();
  await sheet.getByRole('button', { name: 'Send request' }).click();
  await expect(sheet.getByTestId('message-request-sent')).toBeVisible({ timeout: 30_000 });
  await sheet.getByRole('button', { name: 'Done' }).click();
  await expect(roProfile.getByRole('button', { name: 'Request sent' })).toBeVisible({ timeout: 30_000 });
  // Sealed on the device: the text never leaves it in clear.
  expect(wire.filter((entry) => entry.includes(suffix) && entry.includes('pottery'))).toEqual([]);

  // Ro sees the request above "say you've met", with the first message under the card.
  await people(page);
  const stack = page.getByRole('region', { name: 'Wants to message you' });
  await expect(stack).toBeVisible({ timeout: 60_000 });
  const card = page.getByTestId('message-request-card');
  await expect(card).toHaveAccessibleName(`${seName} wants to message you.`);
  await expect(page.getByTestId('message-request-text')).toHaveText(text);
  // Declining is silent and listed in Settings with Undo.
  await page.getByRole('button', { name: `Decline message request from ${seName}` }).click();
  await expect(page.getByText(`Declined ${seName}. You can undo this in Settings.`)).toBeVisible();
  await expect(card).toHaveCount(0);
  const roSettings = await privacy(page);
  await roSettings.getByRole('button', { name: `Undo decline: ${seName}` }).click();
  await expect(roSettings.getByRole('status')).toHaveText(`${seName} is back in your requests in People.`);
  await page.keyboard.press('Escape');
  // The sender still sees "Request sent".
  await se.page.reload();
  await people(se.page);
  await se.page.getByRole('button', { name: `View ${roName}'s profile` }).click();
  await expect(se.page.getByRole('region', { name: 'Profile details' }).getByRole('button', { name: 'Request sent' })).toBeVisible({ timeout: 30_000 });

  // Accept: a normal encrypted chat opens, starting with the request.
  await people(page);
  await page.getByRole('button', { name: `Accept message request from ${seName}` }).click({ timeout: 60_000 });
  await expect(page.getByTestId('message-request-label')).toBeVisible({ timeout: 60_000 });
  await expect(page.locator('.message-bubble, [data-component=MessageBubble]').filter({ hasText: text }).first()).toBeVisible();
  // Accepting does not make them "met".
  await people(page);
  await expect(page.getByTestId('message-request-card')).toHaveCount(0);
  await se.page.close();
  await fa.page.close();
});
