import { test, expect } from '@playwright/test';
import { proofCaptions } from './proof';
import { settled } from '../settle';
import { mockPlaces } from '../contact-helpers';
import { enrollAuthenticator, account, addContact, cliDevice, expectContact, logIn, opened, openContact, signUp, signedIn, PASSWORD } from './backend';

test('a second browser logs in and contacts sync both ways', async ({ browser }) => {
  const a = account('two');
  const one = await (await browser.newContext()).newPage();
  const two = await (await browser.newContext()).newPage();
  await mockPlaces(one);
  await mockPlaces(two);
  await signUp(one, a);
  await addContact(one, { name: 'Ana Duarte', phone: '+351 912 345 678' });

  // The new device restores the contact book at login.
  await logIn(two, a, await enrollAuthenticator(one));
  const pane = await openContact(two, 'Ana Duarte');
  await expect(pane.getByRole('link', { name: /Call \+351 912 345 678/ })).toBeVisible();

  // An edit on device two reaches device one through the background sync loop.
  await pane.getByRole('button', { name: 'Edit contact' }).click();
  const edit = two.getByRole('region', { name: 'Edit contact' });
  await edit.getByLabel('Name', { exact: true }).fill('Ana Duarte Silva');
  await edit.getByRole('button', { name: 'Save contact' }).click();
  await expect(two.getByRole('region', { name: 'Contact details' }).getByRole('heading', { name: 'Ana Duarte Silva' })).toBeVisible();
  await one.goto('/#people');
  await expectContact(one, 'Ana Duarte Silva');

  // …and a contact added on device one shows up on device two.
  await addContact(one, { name: 'Bea Costa' });
  await two.goto('/#people');
  await expectContact(two, 'Bea Costa');
});

test('link a new browser with the QR link and match code, without the account password', async ({ page: signedInPage, browser }, info) => {
  const a = account('pair');
  const fresh = await (await browser.newContext()).newPage();
  await mockPlaces(signedInPage);
  await signUp(signedInPage, a);
  await addContact(signedInPage, { name: 'Cleo Park', photo: true });

  await fresh.goto('/#people');
  await opened(fresh);
  await fresh.getByRole('button', { name: 'Sign up', exact: true }).click();
  await fresh.getByRole('tab', { name: 'Link this device' }).click();
  await fresh.getByRole('button', { name: 'Show link' }).click();
  await expect(fresh.getByRole('img', { name: 'QR code to link this device' })).toBeVisible();
  const link = await fresh.getByLabel('Link for the other device').inputValue();
  const code = await fresh.getByLabel('Match code').textContent();
  expect(link).toContain('#purpose=device-pair');

  // The signed-in device opens the link (what scanning the QR does) and compares the code.
  await signedInPage.goto(link);
  const dialog = signedInPage.getByRole('dialog', { name: 'Link a new device?' });
  await expect(dialog.getByLabel('Match code')).toHaveText(code!);
  await signedInPage.screenshot({ path: info.outputPath('approve-device.png') });
  await dialog.getByRole('button', { name: 'Approve' }).click();
  await expect(dialog).toHaveCount(0);

  const finish = fresh.getByRole('form', { name: 'Finish linking' });
  await finish.getByLabel('Device password').fill(PASSWORD);
  await finish.getByRole('button', { name: 'Finish linking' }).click();
  await signedIn(fresh, a);
  const paired = await openContact(fresh, 'Cleo Park');
  await expect(paired.getByRole('img', { name: 'Photo of Cleo Park' })).toBeVisible();
});

test('browser and CLI are two devices of one account: contacts cross both ways', async ({ page }, info) => {
  const captions = proofCaptions(info);
  const a = account('cli');
  await mockPlaces(page);
  await signUp(page, a);

  const cli = cliDevice();
  await cli.login(a.email);
  const added = cli.run(['contacts', 'add', '--name', 'Dario from CLI', '--phone', '+39 333 1234567', '--home-city', 'Rome, Italy']);
  expect(added.sync.pending).toBe(0);

  // The browser's sync loop pulls the CLI contact.
  await page.goto('/#people');
  await expectContact(page, 'Dario from CLI');
  const pane = await openContact(page, 'Dario from CLI');
  await expect(pane.getByRole('link', { name: /Call \+39 333 1234567/ })).toBeVisible();
  captions.endStep('Sign in on the browser and CLI, then open the contact added by the CLI.');

  // A browser contact (and its fields) reaches the CLI.
  await addContact(page, { name: 'Eva from browser', phone: '+34 600 111 222', city: 'Lisbon, Portugal' });
  await expect
    .poll(() => {
      const list = cli.run(['contacts', 'list']) as { name: string; phone: string; home_cities: { name: string }[] }[];
      return list.find((c) => c.name === 'Eva from browser') ?? null;
    }, { timeout: 30000, intervals: [1000, 2000] })
    .toMatchObject({ phone: '+34 600 111 222', home_cities: [{ name: 'Berlin, Germany' }, { name: 'Lisbon, Portugal' }] });

  await page.goto('/#people');
  await expectContact(page, 'Dario from CLI');
  await expectContact(page, 'Eva from browser');
  await settled(page);
  await page.screenshot({ path: info.outputPath('browser-cli-contacts.png'), scale: 'css' });
  captions.endStep('Save a contact in the browser. The CLI verifies its phone number and cities.');

  // A CLI delete removes it in the browser.
  const list = cli.run(['contacts', 'list']) as { id: string; name: string }[];
  cli.run(['contacts', 'delete', list.find((c) => c.name === 'Dario from CLI')!.id]);
  await page.goto('/#people');
  await expectContact(page, 'Dario from CLI', false);
  captions.endStep('Delete the first contact from the CLI and check that it disappears in the browser.');
  await captions.save();
});
