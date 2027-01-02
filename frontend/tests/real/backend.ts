import { mockPrivatePhotoChecker } from "./profile-photo-fixture";
/**
 * Helpers for the real-backend e2e tests (playwright.real.config.ts): accounts with email codes
 * from the server's development mailbox, the add-contact UI, and the native CLI as a second
 * device. Synthetic data only (`example.test` addresses).
 */
import { expect, type Locator, type Page } from '@playwright/test';
import { createHmac } from 'node:crypto';
import { spawnSync } from 'node:child_process';
import { mkdtempSync, readFileSync, existsSync, readdirSync, statSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import QRCode from 'qrcode';
import { API_URL, FAKE_CAMERA } from '../../playwright.real.config';
import { closeSettings, openSettings } from '../settings';
import { chooseSecondStep, expectSecondStep } from '../security';

/** Signed in (no name on screen since 28 Nov 2026: AccountGate marks <html data-signed-in>). */
export const signedInMarker = (page: Page) => page.locator('html[data-signed-in]');

/**
 * Open the People filter and one of its buttons or rows, signed in. Right after a load the page is
 * rebuilt once when the session is back, which closes a filter opened before that: wait for the
 * session, and begin again if the filter went away in between.
 */
export async function openInPeopleFilter(page: Page, steps: (string | RegExp)[], then: Locator) {
  await expect(signedInMarker(page)).toHaveCount(1, { timeout: 30_000 });
  const panel = page.getByRole('dialog', { name: 'Filter people', exact: true });
  await expect(async () => {
    if (!(await panel.isVisible())) await page.getByRole('button', { name: 'Search and filter', exact: true }).click({ timeout: 2_000 });
    // A new try begins at the filters, not on the page the last one had reached.
    const back = panel.getByRole('button', { name: 'Back', exact: true });
    if (await back.isVisible()) await back.click({ timeout: 2_000 });
    for (const name of steps) await panel.getByRole('button', { name }).click({ timeout: 2_000 });
    await expect(then).toBeVisible({ timeout: 2_000 });
  }).toPass({ timeout: 30_000 });
}
/** Open the account sheet: Settings → Account and profile → Account, sync and log out. */
export async function openAccount(page: Page) {
  const menu = await openSettings(page, 'Account and profile');
  await menu.getByRole('button', { name: 'Account, sync and log out' }).click();
  return page.getByRole('dialog', { name: 'Account' });
}
import { writeFileSync } from 'node:fs';
import { eventForm, spaceForm } from '../gathering-forms';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../..');
/** The server writes codes here in development mode (`.local/development-mailbox/<id>`). */
export const MAILBOX = process.env.SOCIALHUB_MAILBOX ?? path.join(root, '.local/development-mailbox');
const CLI = process.env.SOCIALHUB_CLI ?? path.join(root, 'target/debug/socialhub');

const SEED_FEED = path.join(root, "target/debug/examples/seed_web_feed");

export const PASSWORD = 'correct horse battery staple 42';
export function account(label: string) {
  const id = `${label}-${Date.now().toString(36)}${Math.random().toString(36).slice(2, 6)}`;
  return { email: `${id}@example.test`, username: id.replace(/[^a-z0-9]/g, '').slice(0, 24), password: PASSWORD };
}
export type Account = ReturnType<typeof account>;

/** The newest code the server mailed to `email` (files are named by verification id). */
export async function mailCode(email: string, after = 0, previousMessages: ReadonlySet<string> = new Set()) {
  let code = '';
  await expect
    .poll(() => {
      if (!existsSync(MAILBOX)) return '';
      const mails = readdirSync(MAILBOX)
        .filter((f) => !previousMessages.has(f))
        .map((f) => path.join(MAILBOX, f))
        .map((f) => ({ f, t: statSync(f).mtimeMs, m: JSON.parse(readFileSync(f, 'utf8')) as { email: string; code: string } }))
        .filter((x) => x.m.email === email && typeof x.m.code === 'string' && x.t >= after - 1000)
        .sort((a, b) => b.t - a.t);
      return (code = mails[0]?.m.code ?? '');
    }, { message: `email code for ${email} in ${MAILBOX}` })
    .not.toBe('');
  return code;
}

/** Read the exact message created by this form, including when signup and login send in the same second. */
async function requestCode(page: Page, form: Locator, email: string) {
  const pending = page.waitForResponse((response) =>
    response.request().method() === "POST" && response.url().endsWith("/auth/email/request") && response.ok(),
  );
  await form.getByRole("button", { name: "Send code" }).click();
  const { verification_id: id } = await (await pending).json() as { verification_id: string };
  const file = path.join(MAILBOX, id);
  let code = "";
  await expect.poll(() => {
    if (!existsSync(file)) return "";
    const mail = JSON.parse(readFileSync(file, "utf8")) as { email: string; code: string };
    return (code = mail.email === email ? mail.code : "");
  }, { message: "the requested message in the development mailbox" }).toMatch(/^\d{6}$/);
  return code;
}

/** Wait until the core worker is up and the sign-in screen (or the app) is shown. */
export async function opened(page: Page) {
  await expect(page.getByRole('status').filter({ hasText: 'Opening SocialHub' })).toHaveCount(0, { timeout: 30000 });
}
/** Sign up through the form up to "Create account" (the optional photo steps follow). */
/**
 * Sign up through the form. The launch gift sheet ("You’re one of the first 100") is dismissed
 * whenever it appears unless `dismissGift: false` (billing-welcome checks the sheet itself).
 */
export async function startSignUp(page: Page, a: Account, entry?: Locator, { dismissGift = true } = {}) {
  if (dismissGift) await dismissPlanWelcomeWhenShown(page);
  if (!entry) {
    await page.goto('/#people');
    await opened(page);
  }
  await (entry ?? page.getByRole('button', { name: /^Sign up(?: to sync)?$/ })).click();
  const form = page.getByRole('form', { name: 'Sign up' });
  await form.getByLabel('Email').fill(a.email);
  const code = await requestCode(page, form, a.email);
  await form.getByLabel('Code from the email').fill(code);
  await form.getByLabel('Username').fill(a.username);
  await form.getByLabel('Password', { exact: true }).fill(a.password);
  await form.getByLabel('Confirm password', { exact: true }).fill(a.password);
  await form.getByRole('button', { name: 'Create account' }).click();
  await signedIn(page, a);
}
export async function signUp(page: Page, a: Account, entry?: Locator) {
  await startSignUp(page, a, entry);
  await skipProfilePhotos(page, a.username);
}
/**
 * After a signup: step 1 offers the optional public photo, step 2 asks for the private name
 * (required; connections see it instead of the username). By default the username is used, so
 * specs that look people up by username still work. A generated private photo completes the required step; the public photo is skipped.
 */
const planWelcomeHandled = new WeakSet<Page>();
export async function dismissPlanWelcomeWhenShown(page: Page) {
  if (!planWelcomeHandled.has(page)) {
    planWelcomeHandled.add(page);
    await page.addLocatorHandler(page.locator('[data-component="PlanWelcomeSheet"].plan-welcome-sheet'), async (sheet) => {
      await sheet.getByRole('button', { name: 'Got it', exact: true }).click();
    });
  }
}

export async function skipProfilePhotos(page: Page, privateName: string, { dismissGift = true } = {}) {
  if (dismissGift) await dismissPlanWelcomeWhenShown(page);
  // Public picture first, then the private name and face photo (owner, 23 Dec 2026).
  await skipPublicPhoto(page);
  await fillPrivateName(page, privateName);
  await skipRemainingSignupSteps(page, { dismissGift });
}
/** Signup step 1: skip the optional public picture. */
export async function skipPublicPhoto(page: Page) {
  const step = page.getByRole('dialog', { name: 'Add a public photo' });
  await step.getByRole('button', { name: 'Skip for now' }).click();
  await expect(step).toHaveCount(0);
}
/**
 * After the private step: skip backgrounds, interests and contact import. The plan welcome sheet
 * that follows signup is dismissed whenever it shows (unless a spec checks it itself).
 */
export async function skipRemainingSignupSteps(page: Page, { dismissGift = true } = {}) {
  if (dismissGift) await dismissPlanWelcomeWhenShown(page);
  await page.getByRole('dialog', { name: 'Add a background' }).getByRole('button', { name: 'Skip for now' }).click();
  await page.getByRole('dialog', { name: 'What are you into?' }).getByRole('button', { name: 'Skip for now' }).click();
  await page.getByRole('dialog', { name: 'Add your people' }).getByRole('button', { name: 'Skip for now' }).click();
  await expect(page.getByRole('dialog', { name: /^(Add a photo of your face|Add a public photo|Add a background|What are you into\?)$/ })).toHaveCount(0);
}
/** A drawn picture for the mocked face check: nobody's photo. */
export async function drawnPicture(page: Page) {
  const data = await page.evaluate(() => {
    const canvas = document.createElement('canvas');
    canvas.width = canvas.height = 640;
    const paint = canvas.getContext('2d')!;
    paint.fillStyle = 'rgb(75,115,175)';
    paint.fillRect(0, 0, 640, 640);
    paint.fillStyle = 'rgb(224,172,105)';
    paint.fillRect(160, 160, 320, 320);
    return canvas.toDataURL('image/jpeg', 0.95).split(',')[1];
  });
  return { name: 'signup-fixture.jpg', mimeType: 'image/jpeg', buffer: Buffer.from(data, 'base64') };
}
/** Signup step 2: save a generated private photo (the face check is mocked). */
export async function addPrivatePhoto(page: Page) {
  const step = page.getByRole('dialog', { name: 'Add a photo of your face' });
  await mockPrivatePhotoChecker(page.context());
  // The step's own file input (tapping the picture or "Choose a photo" opens it).
  await step.getByLabel('Add a photo of your face', { exact: true }).setInputFiles(await drawnPicture(page));
  await step.getByRole('button', { name: 'Use this photo' }).click();
  await expect(step.getByRole('button', { name: 'Change photo', exact: true })).toBeVisible({ timeout: 60_000 });
}
/** Signup step 2: type the private name and save a generated private photo if none is saved yet. */
export async function fillPrivateName(page: Page, privateName: string) {
  const step = page.getByRole('dialog', { name: 'Add a photo of your face' });
  await step.getByRole('textbox', { name: 'Private name' }).fill(privateName);
  const next = step.getByRole('button', { name: 'Continue' });
  // Continue is enabled once a photo is saved (or lockdown waives it).
  if (!await next.isEnabled()) await addPrivatePhoto(page);
  await expect(next).toBeEnabled({ timeout: 60_000 });
  await next.click();
  await expect(step).toHaveCount(0, { timeout: 30_000 });
}
function totp(secret: string, step = Math.floor(Date.now() / 30_000)) {
  const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
  const bits = [...secret].map((character) => alphabet.indexOf(character).toString(2).padStart(5, '0')).join('');
  const seed = Buffer.from(bits.match(/.{8}/g)!.map((byte) => Number.parseInt(byte, 2)));
  const counter = Buffer.alloc(8);
  counter.writeBigUInt64BE(BigInt(step));
  const hash = createHmac('sha1', seed).update(counter).digest();
  return String((hash.readUInt32BE(hash.at(-1)! & 15) & 0x7fffffff) % 1_000_000).padStart(6, '0');
}

/**
 * Settings → Security → Login on a new device → Authenticator app (docs/specs/login.md):
 * set up the app and make it the second step. Returns the setup key.
 */
export async function enrollAuthenticator(page: Page) {
  await openSettings(page, 'Security');
  await chooseSecondStep(page, 'Authenticator app');
  const dialog = page.getByRole('dialog', { name: 'Set up an authenticator app' });
  await expect(dialog.getByRole('img', { name: 'Authenticator setup QR code' })).toBeVisible();
  const secret = (await dialog.getByLabel('Setup key', { exact: true }).textContent())!.replace(/\s/g, '');
  // Enroll with the previous code so an immediate sign-in can use a fresh one.
  // Leave time for the submit request before the previous counter expires.
  await expect.poll(() => Date.now() % 30_000 < 23_000).toBe(true);
  await dialog.getByLabel('Code from the app').fill(totp(secret, Math.floor(Date.now() / 30_000) - 1));
  await dialog.getByRole('button', { name: 'Turn on' }).click();
  await expect(dialog).toHaveCount(0);
  await expectSecondStep(page, 'Authenticator app');
  await closeSettings(page);
  return secret;
}

/** Email + password on a fresh browser, then the second step: the authenticator code when a
 * setup key is given, else the emailed code from the development mailbox. */
export async function logIn(page: Page, a: Account, secret?: string) {
  await dismissPlanWelcomeWhenShown(page);
  await page.goto('/#people');
  await opened(page);
  await openGuestLogin(page);
  const form = page.getByRole('form', { name: 'Log in' });
  await expect(form.getByRole('button', { name: 'Log in with a passkey' })).toBeEnabled();
  await form.getByLabel('Email').fill(a.email);
  await form.getByLabel('Password').fill(a.password);
  const sent = page.waitForResponse((r) => r.request().method() === 'POST' && r.url().endsWith('/auth/login/password'));
  await form.getByRole('button', { name: 'Log in with password' }).click();
  const step = await (await sent).json() as { step?: string };
  if (step.step === 'authenticator') {
    await form.getByLabel('Authenticator code').fill(totp(secret!));
    await form.getByRole('button', { name: 'Log in', exact: true }).click();
  } else if (step.step === 'email_code') {
    await form.getByLabel('Code from the email').fill(latestMailCode(a.email));
    await form.getByRole('button', { name: 'Log in', exact: true }).click();
  }
  await signedIn(page, a);
}
/** The newest login code the development server wrote for `email`. */
export function latestMailCode(email: string) {
  const files = readdirSync(MAILBOX).map((name) => path.join(MAILBOX, name))
    .filter((file) => statSync(file).isFile()).sort((x, y) => statSync(y).mtimeMs - statSync(x).mtimeMs);
  for (const file of files) {
    const mail = JSON.parse(readFileSync(file, 'utf8')) as { email?: string; code?: string };
    if (mail.email === email && mail.code) return mail.code;
  }
  throw new Error(`no code for ${email} in the development mailbox`);
}
export async function openGuestLogin(page: Page) {
  await page.getByRole('button', { name: /^Sign up(?: to sync)?$/ }).click();
  await page.getByRole('tab', { name: 'Log in' }).click();
}
export async function signedIn(page: Page, a: Account) {
  await expect(page.locator('html')).toHaveAttribute('data-signed-in', a.username, { timeout: 30000 });
  await expect(page.locator('.guest-intro, .landing')).toHaveCount(0);
}

const contactsGrid = (page: Page) => page.getByRole('main');
/** A contact card in the People view. */
export const contactCard = (page: Page, name: string) => contactsGrid(page).getByRole('button', { name: new RegExp(name) }).first();

/** Add a contact through the real add-contact UI: photo, name, phone, extra home city. */
export async function addContact(page: Page, c: { name: string; phone?: string; city?: string; photo?: boolean; email?: string; notes?: string }) {
  await page.goto('/#people');
  // The scanner opens with the camera: make sure no QR from an earlier test is in front of it.
  await showToCamera(page, null);
  await page.getByRole('button', { name: 'Add contact', exact: true }).click();

  await page.getByRole('button', { name: 'Add a contact manually' }).click();
  // Fixture people behind the form are marked demo filler only, never real contacts.
  await expect(page.locator('.contact-people .profile-card').filter({ hasText: 'Lena' }).filter({ hasNot: page.locator('.dummy-label') })).toHaveCount(0);
  const form = page.getByRole('region', { name: 'Enter a contact' });
  if (c.photo) {
    await form.getByLabel('Take or choose a photo of you two').setInputFiles({ name: 'us.png', mimeType: 'image/png', buffer: await QRCode.toBuffer(`photo of ${c.name}`, { width: 300 }) });
    await page.getByRole('button', { name: 'Use this photo' }).click();
    await expect(form.getByRole('img', { name: 'Contact photo' })).toBeVisible();
  }
  await form.getByLabel('Name', { exact: true }).fill(c.name);
  if (c.city) {
    await form.getByRole('textbox', { name: 'Home address' }).fill(c.city.slice(0, 4));
    await form.getByRole('list', { name: 'Address suggestions' }).getByRole('button', { name: c.city, exact: true }).click();
  }
  if (c.phone) await form.getByLabel('Phone number').fill(c.phone);
  if (c.email) await form.getByLabel('Email', { exact: true }).fill(c.email);
  if (c.notes) await form.getByLabel('Notes', { exact: true }).fill(c.notes);
  await form.getByRole('button', { name: 'Save contact' }).click();
  const pane = page.getByRole('region', { name: 'Contact details' });
  await expect(pane.getByRole('heading', { name: c.name })).toBeVisible();
  return pane;
}

/** Open a contact's details from the People view (reloading so the list is fresh). */
export async function openContact(page: Page, name: string) {
  await page.goto('/#people');
  // People cards show the first name; their label keeps the full one (0abee53e).
  const card = page.getByRole('button', { name: `View ${name}'s profile` }).filter({ visible: true }).first();
  await expect(card).toBeVisible();
  await card.click();
  const pane = page.getByRole('region', { name: 'Contact details' });
  await expect(pane.getByRole('heading', { name })).toBeVisible();
  return pane;
}

/** Wait until the People view lists `name` (sync loop or reload). */
export async function expectContact(page: Page, name: string, present = true) {
  await expect
    .poll(
      async () => {
        await signedInMarker(page).waitFor({ state: 'attached' });
        // People cards show only the first name; their label keeps the full one (0abee53e).
        return page.evaluate((n) => document.body.innerText.includes(n)
          || [...document.querySelectorAll('[aria-label]')].some((e) => e.getAttribute('aria-label')!.startsWith(`View ${n}'s profile`)), name);
      },
      { timeout: 30000, intervals: [500, 1000, 2000] },
    )
    .toBe(present);
}

/** The native CLI as another device of the same account (own journal in a temp dir). */
/**
 * Grant an account the test entitlement from a CLI device, then sign that device out. Its free key
 * packages go with it, so a new chat claims the account's open browser (the server takes any free
 * package) and not a device that never comes online again to add the others.
 */
export async function entitle(a: Account) {
  const cli = cliDevice();
  await cli.login(a.email);
  cli.run(['development-entitlement']);
  cli.run(['logout']);
}

export function cliDevice() {
  const session = path.join(mkdtempSync(path.join(tmpdir(), 'socialhub-cli-')), 'session.json');
  const run = (args: string[], input: string[] = [PASSWORD]) => {
    const r = spawnSync(CLI, args, {
      input: input.map((l) => `${l}\n`).join(''),
      env: { ...process.env, SOCIALHUB_SESSION: session, SOCIALHUB_API_URL: API_URL },
      encoding: 'utf8',
      timeout: 60000,
    });
    if (r.status !== 0) throw new Error(`socialhub ${args.join(' ')} failed (${r.status}): ${r.stderr}`);
    return r.stdout.trim() ? JSON.parse(r.stdout) : null;
  };
  /** Log this CLI device in: email code from the dev mailbox, then the password. */
  const login = async (email: string) => {
    const sent = Date.now();
    const { verification_id } = run(['email-code', email], []);
    run(['login', email, '--verification-id', verification_id], [await mailCode(email, sent), PASSWORD]);
  };
  function seedFeed() {
    const result = spawnSync(SEED_FEED, { input: PASSWORD + "\n", env: { ...process.env, SOCIALHUB_SESSION: session }, encoding: "utf8", timeout: 60_000 });
    if (result.status !== 0) throw new Error(result.stderr || String(result.error));
  }
  /** Plain-text output (commands that print a QR code or a link, not JSON). */
  const text = (args: string[], input: string[] = [PASSWORD]) => {
    const r = spawnSync(CLI, args, {
      input: input.map((l) => `${l}\n`).join(''),
      env: { ...process.env, SOCIALHUB_SESSION: session, SOCIALHUB_API_URL: API_URL },
      encoding: 'utf8',
      timeout: 60000,
    });
    if (r.status !== 0) throw new Error(`socialhub ${args.join(' ')} failed (${r.status}): ${r.stderr}`);
    return r.stdout;
  };
  return { run, text, login, session, seedFeed };
}

/** The WASM load timings the core worker reports (`session.timings`, logged on start). */
export function captureCoreTimings(page: Page) {
  const timings: { wasm_ms: number; restore_ms: number }[] = [];
  page.on('console', async (message) => {
    if (!message.text().startsWith('[socialhub-core] wasm')) return;
    const value = await message.args()[1]?.jsonValue().catch(() => null);
    if (value) timings.push(value as { wasm_ms: number; restore_ms: number });
  });
  return timings;
}

/**
 * The guest sheet: the private name (guests have no username since 30 Nov 2026) and the consent;
 * fill it and continue (the identity is created after).
 */
export async function acceptProfileSheet(page: Page, name: string) {
  const sheet = page.getByRole('dialog', { name: /Your profile|Updated terms/ });
  await expect(sheet).toBeVisible();
  await expect(sheet.getByRole('textbox', { name: 'Username' })).toHaveCount(0);
  await sheet.getByRole('textbox', { name: 'Your name' }).fill(name);
  await sheet.getByRole('checkbox', { name: /I’m 16 or older and accept the Terms of Use and the Privacy Policy/ }).check();
  await sheet.getByRole('button', { name: 'Continue' }).click();
  await expect(sheet).toHaveCount(0);
}
/** Someone without an account who gave their name earlier: scanning connects them at once. */
export async function nameGuest(page: Page, name: string) {
  // The start page shows someone new "Log in"; the profile button is on the other sections.
  await page.goto('/#posts');
  await opened(page);
  await page.getByRole('button', { name: 'Your profile', exact: true }).click();
  await acceptProfileSheet(page, name);
  // Their own profile opens now: leave only after it has, or it lies over the next page.
  await expect(page.getByRole('region', { name: 'Profile details' })).toBeVisible();
}
export const introduceSheet = (page: Page) => page.getByRole('dialog', { name: 'Introduce yourself' });
/** The "Message" button of a person just scanned. */
export const scannedMessage = (page: Page) => page.getByRole('region', { name: /details$/ }).getByRole('button', { name: 'Message', exact: true });
/** From the scanned profile to the sheet their first message opens, filled in; the button that sends is returned. */
export async function writeFirst(page: Page, name: string, text = 'Hello from the scan') {
  await mockPrivatePhotoChecker(page.context());
  await scannedMessage(page).click({ timeout: 60_000 });
  await page.getByRole('textbox', { name: 'Message', exact: true }).fill(text);
  await page.getByRole('button', { name: 'Send', exact: true }).click();
  const sheet = introduceSheet(page);
  await sheet.locator('input[type=file]').setInputFiles(await drawnPicture(page));
  await expect(sheet.getByRole('img', { name: 'Your picture' })).toBeVisible({ timeout: 60_000 });
  await sheet.getByLabel('What do people call you?').fill(name);
  await sheet.getByRole('checkbox').check();
  return sheet.getByRole('button', { name: /^Send to / });
}
export const sentBubble = (page: Page, text = 'Hello from the scan') => page.locator('[data-component=MessageBubble]').filter({ hasText: text }).first();
/** A guest name unique to this run (names need not be unique; it is also a valid username). */
export function guestName(label: string) {
  return `${label}_${Date.now().toString(36).slice(-5)}${Math.random().toString(36).slice(2, 4)}`.slice(0, 40);
}

/**
 * Put a QR code in front of the (fake) camera: render the PNG on white at camera size and
 * write it as the MJPEG frame Chromium plays (playwright.real.config.ts FAKE_CAMERA). Call it
 * before the scanner opens; the scanner then decodes it like a real camera frame.
 */
export async function showToCamera(page: Page, png: Buffer | null) {
  // A separate context: pages opened with browser.newPage() can't open more pages.
  // The camera picture is the same for every project: no phone scale or mobile layout.
  const scratch = await page.context().browser()!.newContext({ viewport: { width: 640, height: 480 }, deviceScaleFactor: 1, isMobile: false, hasTouch: false });
  const frame = await scratch.newPage();
  try {
    await frame.setViewportSize({ width: 640, height: 480 });
    // null: an empty white frame (nothing to scan). 460 px is twice the QR's own 230: every module
    // keeps its shape (at 300 px some were stretched and a few codes couldn't be read at all).
    await frame.setContent(png ? `<body style="margin:0;background:#fff;display:grid;place-items:center;height:480px"><img alt="" style="width:460px;height:460px;image-rendering:pixelated" src="data:image/png;base64,${png.toString('base64')}"></body>` : '<body style="margin:0;background:#fff;height:480px"></body>');
    writeFileSync(FAKE_CAMERA, await frame.screenshot({ type: 'jpeg', quality: 95 }));
  } finally {
    await scratch.close();
  }
}

/**
 * Accept the request card of `name` at the top of People ("We've met"), then leave the "where
 * you met" form it opens (docs/specs/invite-links.md) without saving a contact.
 */
export async function acceptRequest(page: Page, name: string, timeout = 30_000) {
  await page.locator(`button[aria-label="We’ve met: accept ${name}"]:visible`).first().click({ timeout });
  await expect(page.getByRole('textbox', { name: 'Name', exact: true })).toHaveValue(name, { timeout });
  await page.getByRole('button', { name: 'Back to people' }).click();
}

/**
 * Event creation names a space: add a new one on the spot with a real address (found on the
 * map; the first result), which the event then uses.
 */
export async function addEventSpace(page: Page, event: Awaited<ReturnType<typeof eventForm>>, name: string, query: string) {
  await event.to('where');
  await event.root.getByRole('button', { name: 'Add a new space' }).click();
  const space = await spaceForm(page);
  await space.root.getByLabel('Space name').fill(name);
  await space.to('address');
  await space.root.getByLabel('Location', { exact: true }).fill(query);
  await space.root.getByRole('button', { name: 'Find on the map' }).click();
  await space.root.locator('.space-place-results button, .sheet-rows .sheet-row').first().click();
  await space.submit();
  await expect.poll(async () => await space.root.count() === 0 || await space.root.getByRole('alert').isVisible(), { timeout: 15_000 }).toBe(true);
  if (await space.root.count()) throw new Error(`space was not created: ${await space.root.getByRole('alert').innerText()}`);
  await event.expectSpace(name);
}
