import { expect, test, type Browser, type Page } from '@playwright/test';
import { account, skipProfilePhotos, startSignUp } from './backend';
import { editAbout, openOwnAbout } from './own-about';
import { closeSettings, openSettings } from '../settings';
import { inNewLook } from '../refined';

// The public People directory and message requests against the real server, in three signed-up
// browsers and a signed-out visitor (docs/specs/message-requests.md): every public profile is
// listed for everyone after your own circles, nearest public city first; a signed-up user writes
// an end-to-end encrypted first message; the recipient declines silently, undoes it in Settings
// and accepts it into a normal chat that starts with that message.

// interests and filter_profile: the public interests and the public People filter selection
// (945e31eb6, reciprocal People filters; the private selection stays encrypted).
const PUBLIC_FIELDS = ['background_crop', 'background_version', 'city', 'distance_km', 'filter_profile', 'id', 'interests', 'message_requests', 'name', 'photo_version', 'signing_public_key', 'username'];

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

/** About me, edited in place → public display name and city. */
async function publicProfile(page: Page, name: string, city: string) {
  await openOwnAbout(page);
  await editAbout(page, 'name-public', name);
  await editAbout(page, 'city-public', city);
}

/** Where the switches ("allow") or the declined requests are: one group today, two rows with their own sheet in the refined design. */
async function privacy(page: Page, part: 'allow' | 'declined') {
  const menu = await openSettings(page, 'Privacy and security');
  if (await inNewLook(page)) {
    await menu.getByTestId(part === 'allow' ? 'message-requests-row' : 'declined-message-requests-row').click();
    return page.getByRole('dialog', { name: part === 'allow' ? 'Message requests' : 'Declined message requests', exact: true });
  }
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
  const faSettings = await privacy(fa.page, 'allow');
  await (await inNewLook(fa.page) ? faSettings.getByRole('switch', { name: 'Message requests', exact: true })
    : faSettings.getByRole('checkbox', { name: 'Allow message requests from people you haven’t met' })).uncheck();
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
  // Saving the city reloads the directory for it: wait for the list near Copenhagen.
  await expect.poll(async () => {
    const seCards = await cardNames(se.page);
    const roIndex = seCards.findIndex((name) => name.startsWith(`View ${roName}'s`));
    const faIndex = seCards.findIndex((name) => name.startsWith(`View ${faName}'s`));
    const dummyIndex = seCards.findIndex((name) => name.endsWith('dummy profile'));
    return roIndex >= 0 && roIndex < faIndex && (dummyIndex === -1 || faIndex < dummyIndex);
  }, { timeout: 30_000 }).toBe(true);

  // Fa takes no requests: no Message button.
  await se.page.getByRole('button', { name: `View ${faName}'s profile` }).click();
  const faProfile = se.page.getByRole('region', { name: 'Profile details' });
  await expect(faProfile.getByRole('heading', { name: faName }).first()).toBeVisible();
  await expect(faProfile.getByRole('button', { name: 'Message', exact: true })).toHaveCount(0);
  // "We’ve met" stays: it sends a met request the other side confirms (d16ce14fa, 15 Dec 2026).
  await se.page.keyboard.press('Escape');

  // Ro: Message opens a normal chat with Ro in Chats (no separate dialog); the first message
  // sent there is the request.
  await se.page.getByRole('button', { name: `View ${roName}'s profile` }).click();
  const roProfile = se.page.getByRole('region', { name: 'Profile details' });
  await roProfile.getByRole('button', { name: 'Message', exact: true }).click();
  await expect(se.page.getByRole('dialog')).toHaveCount(0);
  await expect(se.page.getByTestId('request-chat-hint')).toBeVisible({ timeout: 30_000 });
  const composer = se.page.getByRole('textbox', { name: 'Message', exact: true });
  await composer.fill(text);
  await se.page.getByRole('button', { name: 'Send', exact: true }).click();
  await expect(se.page.getByTestId('request-chat-waiting')).toHaveText(`Request sent · waiting for Ro. You can write more once they accept.`, { timeout: 30_000 });
  await expect(se.page.locator('[data-component=MessageBubble]').filter({ hasText: text }).first()).toBeVisible();
  await expect(composer).toHaveCount(0);
  await se.page.screenshot({ path: test.info().outputPath('sender-chat-waiting.png') });
  // It is in the sender's own Chats list like any chat.
  await se.page.goto('/#chats');
  await expect(se.page.getByRole('button', { name: new RegExp(`^Open conversation with ${roName}`) })).toBeVisible({ timeout: 30_000 });
  // Sealed on the device: the text never leaves it in clear.
  expect(wire.filter((entry) => entry.includes(suffix) && entry.includes('pottery'))).toEqual([]);

  // Ro has no chat until accepting; the request is a card of the one request stack on People.
  await page.goto('/#chats');
  await expect(page.getByRole('button', { name: new RegExp(`^Open conversation with ${seName}`) })).toHaveCount(0);
  await people(page);
  const stack = page.getByRole('region', { name: 'Requests' });
  await expect(page.getByRole('heading', { name: 'Wants to message you' })).toBeVisible({ timeout: 60_000 });
  await expect(stack).toBeVisible({ timeout: 60_000 });
  const card = page.getByTestId('message-request-card');
  await expect(card).toHaveAccessibleName(`${seName} wants to message you.`);
  await expect(page.getByTestId('message-request-text')).toHaveText(text);
  await page.screenshot({ path: test.info().outputPath('receiver-card.png') });
  // Declining is silent and listed in Settings with Undo.
  await page.getByRole('button', { name: `Decline message request from ${seName}` }).click();
  await expect(page.getByRole('group', { name: `Block or report ${seName}` }).getByRole('status'))
    .toHaveText(`Declined ${seName}. You can undo this in Settings. Also block or report them?`);
  await expect(card).toHaveCount(0);
  const roSettings = await privacy(page, 'declined');
  await roSettings.getByRole('button', { name: `Undo decline: ${seName}` }).click();
  await expect(roSettings.getByRole('status')).toHaveText(`${seName} is back in your requests in People.`);
  await closeSettings(page);
  // The sender still sees the request waiting, after a reload too.
  await se.page.reload();
  await se.page.getByRole('button', { name: new RegExp(`^Open conversation with ${roName}`) }).click({ timeout: 30_000 });
  await expect(se.page.getByTestId('request-chat-waiting')).toBeVisible({ timeout: 30_000 });

  // Accept: a normal encrypted chat opens, starting with the request.
  await people(page);
  await page.getByRole('button', { name: `Accept message request from ${seName}` }).click({ timeout: 60_000 });
  await expect(page.getByTestId('message-request-label')).toBeVisible({ timeout: 60_000 });
  await expect(page.locator('.message-bubble, [data-component=MessageBubble]').filter({ hasText: text }).first()).toBeVisible();
  await page.screenshot({ path: test.info().outputPath('receiver-chat.png') });
  // The sender's chat becomes the normal chat: the request first, the composer back.
  await se.page.goto('/#chats');
  await se.page.getByRole('button', { name: new RegExp(`^Open conversation with ${roName}`) }).click({ timeout: 60_000 });
  await expect(se.page.getByRole('textbox', { name: 'Message', exact: true })).toBeVisible({ timeout: 60_000 });
  await expect(se.page.getByTestId('request-chat-waiting')).toHaveCount(0);
  await expect(se.page.locator('[data-component=MessageBubble]').filter({ hasText: text }).first()).toBeVisible();
  await se.page.screenshot({ path: test.info().outputPath('sender-chat-accepted.png') });
  // Accepting does not make them "met".
  await people(page);
  await expect(page.getByTestId('message-request-card')).toHaveCount(0);
  await se.page.close();
  await fa.page.close();
});
