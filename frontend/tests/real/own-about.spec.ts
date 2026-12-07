import { expect, test, type Page, type Request } from '@playwright/test';
import { account, cliDevice, openAccount, signUp, type Account } from './backend';
import { editAbout, openOwnAbout, showAudience } from './own-about';

// Your own profile, edited in place (owner request, 5 Dec 2026), against the real server and the
// WASM core: no Edit profile button; camera badges on your own picture and background only;
// About me's ways to reach you (add, open, mark public), the text and home city for people
// you've met (end-to-end encrypted: the server never sees them) and the public variants (public
// text checked by the mock moderation). B connects with A and sees the private text; C, a
// stranger, sees only the public text and public links. Native: OwnAboutUITests.

const PRIVATE_ABOUT = 'Baking sourdough on Sundays, ask me for a starter';
const PRIVATE_CITY = 'Potsdam';
const PUBLIC_ABOUT = 'I build bikes and run a repair cafe';

async function connect(sender: Page, recipient: Page, a: Account, b: Account) {
  await openAccount(sender);
  const sending = sender.getByRole('dialog', { name: 'Account' });
  await sending.getByText('Connections and sharing', { exact: true }).click();
  await sending.getByLabel('Find by username').fill(b.username);
  await sending.getByRole('button', { name: 'Find people' }).click();
  await sending.getByRole('button', { name: `Connect with ${b.username}` }).click();
  await expect(sender.getByText(`Connection request sent to ${b.username}.`)).toBeVisible();
  await sending.getByRole('button', { name: 'Close', exact: true }).click();
  await openAccount(recipient);
  const receiving = recipient.getByRole('dialog', { name: 'Account' });
  await receiving.getByText('Connections and sharing', { exact: true }).click();
  await receiving.getByRole('button', { name: `Accept ${a.username}` }).click();
  await expect(receiving.getByRole('button', { name: `Add ${a.username} to close friends` })).toBeVisible();
  await receiving.getByRole('button', { name: 'Close', exact: true }).click();
}
async function entitle(a: Account) {
  const cli = cliDevice();
  await cli.login(a.email);
  cli.run(['development-entitlement']);
}

test('own About me is edited in place; met people see the private text, strangers the public one', async ({ page, browser }, info) => {
  test.setTimeout(360_000);
  const a = account('about-a');
  const b = account('about-b');
  const c = account('about-c');
  const requests: Request[] = [];
  page.on('request', (request) => requests.push(request));
  await signUp(page, a);
  await entitle(a);

  // No Edit profile button; the picture and background carry the camera badge.
  await page.getByRole('button', { name: 'Your profile', exact: true }).click();
  const details = page.getByRole('region', { name: 'Profile details' });
  await expect(details.getByRole('button', { name: 'Edit profile' })).toHaveCount(0);
  await expect(details.locator('[data-edit-badge="picture"]')).toBeVisible();
  await expect(details.locator('[data-edit-badge="background"]')).toBeVisible();
  // The empty texts on your own profile, with the floating +.
  await details.getByRole('tab', { name: 'Events', exact: true }).click();
  await expect(page.getByText('You haven’t added any events yet. Tap + to create one.')).toBeVisible();
  await expect(page.getByRole('button', { name: 'Create event' })).toBeVisible();
  await details.getByRole('tab', { name: 'Projects', exact: true }).click();
  await expect(page.getByText('You haven’t added any projects yet. Tap + to create one.')).toBeVisible();
  await expect(page.getByRole('button', { name: 'Create project' })).toBeVisible();

  await openOwnAbout(page);
  // Empty fields show a placeholder.
  await expect(page.getByTestId('about-private').getByRole('button')).toHaveText('Write something about yourself');
  await editAbout(page, 'about-private', PRIVATE_ABOUT);
  await editAbout(page, 'city-private', PRIVATE_CITY);
  await editAbout(page, 'about-public', PUBLIC_ABOUT);
  // A public text that breaks the guidelines is refused and nothing changes.
  const pub = page.getByTestId('about-public');
  await pub.getByRole('button').first().click();
  await pub.getByRole('textbox').fill('you are worthless');
  await pub.getByRole('button', { name: /^Save/ }).click();
  await expect(pub.getByRole('alert')).toContainText('community guidelines', { timeout: 30_000 });
  await pub.getByRole('button', { name: 'Cancel' }).click();
  await expect(pub.getByRole('button').first()).toHaveText(PUBLIC_ABOUT);

  // Ways to reach me: one private (Signal), one public (Instagram); each circle opens its link.
  await showAudience(page, 'met');
  const ways = page.getByRole('region', { name: 'Shared with people who scan your QR' });
  await ways.getByRole('button', { name: 'Add a way to reach you' }).click();
  await ways.getByRole('textbox', { name: 'Signal' }).fill('aboutbikes.42');
  await ways.getByRole('button', { name: 'Save' }).click();
  await expect(ways.getByRole('button', { name: 'Copy Signal username aboutbikes.42' })).toBeVisible({ timeout: 30_000 });
  // Added on the Everyone version: public at once; the people-you've-met version marks it.
  await showAudience(page, 'public');
  await expect(page.getByTestId('about-audience-note')).toHaveText('Shown on your public profile. Checked against the community guidelines.');
  await expect(ways.getByRole('button', { name: 'Copy Signal username aboutbikes.42' })).toHaveCount(0);
  await ways.getByRole('button', { name: 'Add a way to reach you' }).click();
  await ways.getByRole('combobox', { name: 'Type' }).selectOption('instagram');
  await ways.getByRole('textbox', { name: 'Instagram' }).fill('@about_a_bikes');
  await ways.getByRole('button', { name: 'Save' }).click();
  await expect(ways.getByRole('link', { name: /^Open Instagram/ })).toBeVisible({ timeout: 30_000 });
  await showAudience(page, 'met');
  const insta = ways.getByRole('link', { name: /^Open Instagram .*public$/ });
  await expect(insta).toHaveAttribute('href', /instagram\.com\/about_a_bikes/, { timeout: 30_000 });
  await expect(insta).toHaveAttribute('target', '_blank');
  await page.screenshot({ path: info.outputPath('own-about-edited.png'), fullPage: true });

  // Kept across a reload (the private parts read back from the encrypted private profile).
  await page.reload();
  await openOwnAbout(page);
  await expect(page.getByTestId('about-private').getByRole('button').first()).toHaveText(PRIVATE_ABOUT, { timeout: 30_000 });
  await expect(page.getByTestId('city-private').getByRole('button').first()).toHaveText(PRIVATE_CITY);
  await showAudience(page, 'public');
  await expect(page.getByTestId('about-public').getByRole('button').first()).toHaveText(PUBLIC_ABOUT);
  await showAudience(page, 'met');
  // The private text and city never reach the server in plaintext.
  for (const request of requests) expect(`${request.url()} ${request.postData() ?? ''}`).not.toContain('sourdough on Sundays');

  // B connects and sees the private text and city (decrypted on B's device), no badges.
  const second = await browser.newContext();
  const bPage = await second.newPage();
  await signUp(bPage, b);
  await entitle(b);
  await connect(page, bPage, a, b);
  await expect.poll(async () => {
    await bPage.goto('/#people');
    await bPage.getByRole('button', { name: new RegExp(`^View ${a.username}`) }).first().click({ timeout: 20_000 });
    const pane = bPage.getByRole('region', { name: 'Profile details' });
    await pane.getByRole('tab', { name: 'About me', exact: true }).click({ timeout: 10_000 });
    return (await pane.locator('.about-text').textContent({ timeout: 5_000 }).catch(() => '')) ?? '';
  }, { timeout: 90_000, intervals: [2_000, 5_000] }).toBe(PRIVATE_ABOUT);
  const bPane = bPage.getByRole('region', { name: 'Profile details' });
  await expect(bPane.getByText(`From ${PRIVATE_CITY}`)).toBeVisible();
  await expect(bPane.locator('[data-edit-badge]')).toHaveCount(0);
  // Other people see only the version they may see: no audience switch.
  await expect(bPane.getByTestId('about-audience')).toHaveCount(0);
  await expect(bPane.getByRole('button', { name: 'Edit profile' })).toHaveCount(0);
  await bPane.getByRole('tab', { name: 'Events', exact: true }).click();
  await expect(bPage.getByText('No events yet.')).toBeVisible();
  await expect(bPage.getByText(/match your search/)).toHaveCount(0);
  await bPage.screenshot({ path: info.outputPath('connection-sees-private-about.png') });
  await second.close();

  // C, a stranger: only the public text and the public Instagram link.
  const third = await browser.newContext();
  const cPage = await third.newPage();
  await signUp(cPage, c);
  await cPage.goto('/#people');
  // A stranger finds A in the public People directory, which loads 24 profiles per page as you
  // scroll (693e8328): in a full run A is on a later page, so scroll until the card is there.
  const aCard = cPage.getByRole('button', { name: new RegExp(`^View ${a.username}`) }).first();
  await expect.poll(async () => {
    if (await aCard.isVisible()) return true;
    await cPage.getByTestId('directory-more').scrollIntoViewIfNeeded({ timeout: 5_000 }).catch(() => {});
    return false;
  }, { timeout: 60_000, intervals: [500, 1_000] }).toBe(true);
  await aCard.click();
  const cPane = cPage.getByRole('region', { name: 'Profile details' });
  await cPane.getByRole('tab', { name: 'About me', exact: true }).click();
  await expect(cPane.locator('.about-text')).toHaveText(PUBLIC_ABOUT, { timeout: 30_000 });
  await expect(cPane.getByText(PRIVATE_ABOUT)).toHaveCount(0);
  await expect(cPane.getByRole('link', { name: /^Open Instagram/ })).toHaveAttribute('href', /instagram\.com\/about_a_bikes/);
  await expect(cPane.getByRole('button', { name: /Signal username/ })).toHaveCount(0);
  await expect(cPane.locator('[data-edit-badge]')).toHaveCount(0);
  await cPane.getByRole('tab', { name: 'Projects', exact: true }).click();
  await expect(cPage.getByText('No projects yet.')).toBeVisible();
  await cPage.screenshot({ path: info.outputPath('stranger-sees-public-about.png') });
  await third.close();
});

// Marco's bug (6 Dec 2026): a pasted Signal username link ("…#eu/<long hash>") said "Couldn’t
// save. Try again." Every form of every messenger saves through the real core and server, on
// both versions of About me, and a real mistake gets its own sentence.
test('every messenger form saves on both versions; a mistake gets its own sentence', async ({ page }) => {
  test.setTimeout(240_000);
  const a = account('about-forms');
  await signUp(page, a);
  await page.getByRole('button', { name: 'Your profile', exact: true }).click();
  await openOwnAbout(page);
  const ways = page.getByRole('region', { name: 'Shared with people who scan your QR' });
  const status = ways.getByRole('status');
  const hash = 'Zq3n0wW1g8yVb7Hc2mKx5pLr9tUaE4sDjQf6Nh-_iYoBvTzCkGlXuSe1RdA0Ow2JrjWhp528GHd66K6gLGm5AhKSrzpZ3xS9g';
  const add = async (type: string, label: string, value: string) => {
    await ways.getByRole('button', { name: 'Add a way to reach you' }).click();
    await ways.getByRole('combobox', { name: 'Type' }).selectOption(type);
    await ways.getByRole('textbox', { name: label }).fill(value);
    await ways.getByRole('button', { name: 'Save' }).click();
    await expect(status, `${type} ${value}`).toContainText('Saved.', { timeout: 30_000 });
    await expect(page.getByText('Couldn’t save. Try again.')).toHaveCount(0);
  };
  await showAudience(page, 'met');
  for (const [type, label, value] of [
    ['signal', 'Signal', `signal.me/#eu/${hash}`],
    ['signal', 'Signal', 'name.01'],
    ['signal', 'Signal', '+49 151 2345678'],
    ['whatsapp', 'WhatsApp', 'https://wa.me/4915123456789'],
    ['telegram', 'Telegram', 'https://t.me/forms_example'],
    ['instagram', 'Instagram', '@forms.example'],
    ['bluesky', 'Bluesky', '@forms.bsky.social'],
    ['mastodon', 'Mastodon', '@forms@mastodon.social'],
    ['phone', 'Phone', '+49 30 1234567'],
    ['email', 'Email', 'forms@example.org'],
    ['other', 'Other link', 'https://example.org/forms'],
  ] as const) await add(type, label, value);
  // The same username link pasted as Signal's app link, made public on the Everyone version.
  await showAudience(page, 'public');
  await add('signal', 'Signal', `My Signal: sgnl://signal.me/#eu/${hash}x`);
  // A real mistake: its own sentence, nothing saved.
  await ways.getByRole('button', { name: 'Add a way to reach you' }).click();
  await ways.getByRole('combobox', { name: 'Type' }).selectOption('signal');
  await ways.getByRole('textbox', { name: 'Signal' }).fill('robin');
  await ways.getByRole('button', { name: 'Save' }).click();
  await expect(ways.getByText(/Signal usernames look like name\.42/)).toBeVisible();
  await expect(page.getByText('Couldn’t save. Try again.')).toHaveCount(0);
  // Kept across a reload: the private profile reads them back.
  await page.reload();
  await openOwnAbout(page);
  await showAudience(page, 'met');
  await expect(ways.getByRole('button', { name: 'Copy Signal username name.01' })).toBeVisible({ timeout: 30_000 });
  await expect(ways.getByRole('link', { name: /^Open Signal/ })).toHaveCount(3);
});
