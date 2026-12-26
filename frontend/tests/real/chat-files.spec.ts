/**
 * Voice messages and any file type against the real server and the WASM core
 * (docs/specs/chat-files.md): a voice message recorded in one browser (fake microphone) plays in
 * the other with the sender's waveform; 50 MB and 100 MB files go up in encrypted chunks and
 * download identically on the other side; above 100 MB is refused; nothing readable travels;
 * voice transcripts are made on-device and shared in the chat;
 * guests can't send voice messages or files.
 */
import { expect, test, type Page, type Request } from '@playwright/test';
import { open as openFile, readFile, stat } from 'node:fs/promises';
import { mockPlaces } from '../contact-helpers';
import { documentFiles, svgFile } from '../fixtures/document-attachments.mjs';
import { proofCaptions } from './proof';
import { account, acceptProfileSheet, cliDevice, guestName, openAccount, opened, showToCamera, signedIn, signUp, type Account } from './backend';

import { samplePdf } from '../../src/lib/components/ChatPdfViewer.preview';

const messages = (page: Page) => page.getByRole('log', { name: 'Messages' });

async function connect(sender: Page, recipient: Page, a: Account, b: Account) {
  const sending = await openAccount(sender);
  await sending.getByText('Connections and sharing', { exact: true }).click();
  await sending.getByLabel('Find by username').fill(b.username);
  await sending.getByRole('button', { name: 'Find people' }).click();
  await sending.getByRole('button', { name: `Connect with ${b.username}` }).click();
  await expect(sender.getByText(`Connection request sent to ${b.username}.`)).toBeVisible();
  await sending.getByRole('button', { name: 'Close', exact: true }).click();
  const receiving = await openAccount(recipient);
  await receiving.getByText('Connections and sharing', { exact: true }).click();
  await receiving.getByRole('button', { name: `Accept ${a.username}` }).click();
  await expect(receiving.getByRole('button', { name: `Add ${a.username} to close friends` })).toBeVisible();
  await receiving.getByRole('button', { name: 'Close', exact: true }).click();
}

test('a PDF shared through the installed web target arrives in two independent encrypted chats', async ({ page, browser }, info) => {
  test.setTimeout(180_000);
  const sender = account('sharesender');
  const recipients = [account('sharefirst'), account('sharesecond')];
  const contexts = await Promise.all(recipients.map(() => browser.newContext()));
  const proof = proofCaptions(info);
  try {
    await signUp(page, sender);
    const peers = await Promise.all(contexts.map((context) => context.newPage()));
    for (const [index, peer] of peers.entries()) await signUp(peer, recipients[index]);
    // Remote username discovery requires a validated profile with a subscription in this stack.
    const devices = [];
    for (const user of [sender, ...recipients]) {
      const cli = cliDevice();
      await cli.login(user.email);
      cli.run(['development-entitlement']);
      devices.push(cli);
    }
    const [senderDevice, ...recipientDevices] = devices;
    const recipientIds = recipientDevices.map((device) => device.run(['me']).id);
    // The recipients' CLI devices only grant the entitlement. Signed out, their unclaimed key
    // packages go, so each chat gets the recipient's open web device (the server claims any free
    // package). A chat of CLI devices alone never adds the sender's web device: no device in it
    // comes online again, and the share sheet leaves a chat still waiting for this device out.
    for (const device of recipientDevices) device.run(['logout']);
    for (const [index, peer] of peers.entries()) {
      await connect(page, peer, sender, recipients[index]);
      const recipientId = recipientIds[index];
      const chat = senderDevice.run(['chat-create', recipientId]);
      senderDevice.run(['chat-send', chat.id, 'Ready to share files.']);
    }
    await page.goto('/#chats');
    await opened(page);
    for (const { username } of recipients) {
      await expect(page.getByRole('button', { name: new RegExp(`^Open conversation with ${username}`) }).first()).toBeVisible();
    }
    await expect.poll(() => page.evaluate(() => !!navigator.serviceWorker.controller)).toBe(true);
    const source = 'https://example.test/workshop.pdf';
    proof.begin();
    await page.evaluate(({ pdf, source }) => {
      const form = document.createElement('form');
      form.action = '/share-target';
      form.method = 'POST';
      form.enctype = 'multipart/form-data';
      const url = document.createElement('input');
      url.type = 'hidden';
      url.name = 'url';
      url.value = source;
      const file = document.createElement('input');
      file.type = 'file';
      file.name = 'files';
      const transfer = new DataTransfer();
      transfer.items.add(new File([pdf], 'Workshop plan.pdf', { type: 'application/pdf' }));
      file.files = transfer.files;
      form.hidden = true;
      form.append(url, file);
      document.body.append(form);
      form.requestSubmit();
    }, { pdf: samplePdf(), source });
    const sheet = page.getByRole('dialog', { name: 'Share to SocialHub' });
    await expect(sheet.getByRole('region', { name: '1 item' }).getByText(/2 pages/)).toBeVisible();
    await expect(sheet.getByRole('button', { name: 'New event' })).toHaveCount(0);
    // A chat still waiting for the other device joins the open list once it is ready (it changes
    // in place; the sheet used to keep the list from when it opened).
    for (const { username } of recipients) {
      const target = sheet.getByRole('button', { name: `${username}, Chat` });
      await expect(target).toBeVisible({ timeout: 60_000 });
      await target.click();
    }
    await expect(sheet.getByText('Sent separately to each – no group is created.')).toBeVisible();
    proof.endStep('The web share target shows one PDF with a rendered preview and two selected recipients.');
    await sheet.getByRole('button', { name: 'Send to 2' }).click();
    await expect(sheet).toBeHidden({ timeout: 60_000 });
    proof.endStep('Send queues one encrypted message for each chat.');
    for (const peer of peers) {
      await peer.goto('/#chats');
      await opened(peer);
      await peer.getByRole('button', { name: new RegExp(`^Open conversation with ${sender.username}`) }).first().click();
      await expect(messages(peer).getByText('Workshop plan.pdf', { exact: true })).toHaveCount(1, { timeout: 60_000 });
      await expect(messages(peer)).not.toContainText(source);
    }
    await page.getByRole('button', { name: new RegExp(`^Open conversation with ${recipients[0].username}`) }).first().click();
    await expect(messages(page).getByText('Workshop plan.pdf', { exact: true })).toBeVisible();
    await expect(messages(page).getByRole('button', { name: /Download.*Workshop plan/ })).toHaveCount(0);
    proof.endStep('Both recipients have the PDF, without its source URL.');
  } finally {
    await proof.save();
    await Promise.all(contexts.map((context) => context.close()));
  }
});

/** A file of `size` bytes with a recognisable start (sparse after the header). */
async function bigFile(path: string, size: number, head: string) {
  const handle = await openFile(path, 'w');
  await handle.write(Buffer.from(head), 0, head.length, 0);
  await handle.truncate(size);
  await handle.close();
  return path;
}

/** Start hands-free recording with the same activation as a keyboard or screen reader. */
async function handsFree(page: Page) {
  await page.getByRole('button', { name: 'Record a voice message' }).focus();
  await page.keyboard.press('Enter');
}
async function record(page: Page, seconds: number) {
  await handsFree(page);
  await expect(page.getByRole('timer', { name: 'Recording time' })).toBeVisible({ timeout: 15_000 });
  await page.waitForTimeout(seconds * 1000);
  await page.getByRole('button', { name: 'Pause recording' }).click();
  await expect(page.getByRole('button', { name: 'Play recording' })).toBeVisible({ timeout: 15_000 });
  await page.getByRole('button', { name: 'Send', exact: true }).click();
  await expect(messages(page).locator('.cf-upload')).toHaveCount(0, { timeout: 60_000 });
}

test('a paused voice message resumes and plays for the recipient', async ({ page, browser }, info) => {
  const sender = account('voicetap');
  const recipient = account('voicerecv');
  const other = await browser.newContext();
  const proof = proofCaptions(info);
  const transcript = "Bring the drill on Friday.";
  await page.addInitScript((text) => {
    window.__socialhubRoughTranscript = async () => ({ text, language: "en" });
  }, transcript);
  try {
    const peer = await other.newPage();
    await signUp(page, sender);
    await signUp(peer, recipient);
    for (const user of [sender, recipient]) {
      const cli = cliDevice();
      await cli.login(user.email);
      cli.run(['development-entitlement']);
    }
    await connect(page, peer, sender, recipient);
    await page.goto('/#chats');
    await page.getByRole('button', { name: 'Start a new chat' }).click();
    await page.getByRole('dialog', { name: 'Say hello to someone' }).getByRole('button', { name: new RegExp(recipient.username) }).click();
    await messages(page).waitFor();
    proof.begin();
    const button = (name: string) => page.getByRole('button', { name, exact: true });
    const timer = page.getByRole('timer', { name: 'Recording time' });
    await button('Record a voice message').click();
    await expect(timer).toHaveText('0:01');
    proof.endStep('Tap the microphone to start recording.');
    await button('Pause recording').click();
    await button('Play recording').click();
    await expect.poll(() => page.locator('.voice-strip audio').evaluate((audio: HTMLAudioElement) => audio.currentTime)).toBeGreaterThan(0);
    proof.endStep('Pause and listen to the recording.');
    await button('Resume recording').click();
    await expect(timer).toHaveText('0:02');
    await button('Send').click();
    await expect(messages(page).locator('.cf-voice')).toHaveCount(1, { timeout: 60_000 });
    await expect(messages(page).locator('.cf-upload')).toHaveCount(0, { timeout: 60_000 });
    proof.endStep('Resume recording and send the completed message.');

    await peer.goto('/#chats');
    await opened(peer);
    await peer.getByRole('button', { name: new RegExp(`^Open conversation with ${sender.username}`) }).first().click();
    const voice = messages(peer).locator('.cf-voice').last();
    await expect(voice).toContainText(transcript, { timeout: 60_000 });
    await expect(voice.getByText("Rough transcript")).toBeVisible();
    await expect(messages(peer).locator('.cf-voice')).toHaveCount(1);
    await peer.bringToFront();
    await voice.getByRole('button', { name: 'Play voice message' }).click({ timeout: 60_000 });
    const slider = voice.getByRole('slider');
    const player = peer.locator('audio[data-voice-player]');
    await expect(player).toHaveAttribute('src', /^blob:/);
    await expect.poll(() => player.evaluate((element: HTMLAudioElement) => ({
      error: element.error?.message ?? null,
      played: element.played.length > 0 && element.played.end(0) > 0,
    }))).toEqual({ error: null, played: true });
    expect(Number(await slider.getAttribute('aria-valuemax'))).toBeGreaterThanOrEqual(1.5);
    if (process.env.SOCIALHUB_EXPORT_PROOF === '1') await peer.screenshot({ path: info.outputPath('recipient-playback.png') });
  } finally {
    await proof.save();
    await other.close();
  }
});

test('the sender shortens a long noisy pause before sending, and the recipient gets the shorter file', async ({ page, browser, browserName }) => {
  test.setTimeout(240_000);
  // Linux Chromium: WebCodecs Opus. Firefox and WebKit in E2B cannot encode audio again.
  test.skip(browserName !== 'chromium', 'WebCodecs audio encoding in the test browsers: Chromium');
  const speechFile = process.env.SOCIALHUB_PROOF_SPEECH;
  test.skip(!speechFile, 'Needs the synthetic speech clip (scripts/e2b/suite.sh proof_speech)');
  const speech = (await readFile(speechFile!)).toString('base64');
  const sender = account('voicelongpause');
  const recipient = account('voiceshorter');
  const other = await browser.newContext();
  try {
    await page.addInitScript((speech) => {
      // Linux Chromium records AAC but encodes only Opus: record WebM/Opus here.
      const supported = MediaRecorder.isTypeSupported.bind(MediaRecorder);
      MediaRecorder.isTypeSupported = (type: string) => !type.startsWith('audio/mp4') && supported(type);
      // The microphone: speech, 6 s of fan noise and hum without speech, the speech again, all
      // over the same background noise (docs/specs/chat-files.md "Pauses").
      navigator.mediaDevices.getUserMedia = async () => {
        const context = new AudioContext();
        const stream = context.createMediaStreamDestination();
        const bytes = Uint8Array.from(atob(speech), (c) => c.charCodeAt(0));
        const clip = await context.decodeAudioData(bytes.buffer);
        const noise = context.createBuffer(1, context.sampleRate * 2, context.sampleRate);
        const data = noise.getChannelData(0);
        let pink = 0;
        for (let i = 0; i < data.length; i += 1) {
          pink = 0.97 * pink + 0.03 * (Math.random() * 2 - 1);
          data[i] = 0.25 * pink + 0.01 * Math.sin((2 * Math.PI * 50 * i) / context.sampleRate);
        }
        const bed = context.createBufferSource();
        bed.buffer = noise;
        bed.loop = true;
        bed.connect(stream);
        bed.start();
        const start = context.currentTime + 0.3;
        for (const at of [0, clip.duration + 6]) {
          const voice = context.createBufferSource();
          voice.buffer = clip;
          voice.connect(stream);
          voice.start(start + at);
        }
        await context.resume();
        return stream.stream;
      };
    }, speech);
    const peer = await other.newPage();
    await signUp(page, sender);
    await signUp(peer, recipient);
    for (const user of [sender, recipient]) {
      const cli = cliDevice();
      await cli.login(user.email);
      cli.run(['development-entitlement']);
    }
    await connect(page, peer, sender, recipient);
    await page.goto('/#chats');
    await page.getByRole('button', { name: 'Start a new chat' }).click();
    await page.getByRole('dialog', { name: 'Say hello to someone' }).getByRole('button', { name: new RegExp(recipient.username) }).click();
    await messages(page).waitFor();
    await handsFree(page);
    await expect(page.getByRole('timer', { name: 'Recording time' })).toBeVisible({ timeout: 15_000 });
    await page.waitForTimeout(13_500);
    // One Send: the long pause is found and shortened on the way, without a preview or choice
    // (Marco, 15 Dec 2026).
    await page.getByRole('button', { name: 'Send', exact: true }).click();
    await expect(messages(page).locator('.cf-upload')).toHaveCount(0, { timeout: 60_000 });
    const mine = messages(page).locator('.cf-voice').last();
    await expect(mine.getByRole('button', { name: 'Play voice message' })).toBeVisible({ timeout: 60_000 });
    await expect(page.getByText('Removing pauses…', { exact: true })).toHaveCount(0);
    await expect(mine.getByText(/pauses removed/i)).toHaveCount(0);
    await expect(page.getByRole('button', { name: 'Send original' })).toHaveCount(0);

    await peer.goto('/#chats');
    await opened(peer);
    await peer.getByRole('button', { name: new RegExp(`^Open conversation with ${sender.username}`) }).first().click();
    const voice = messages(peer).locator('.cf-voice').last();
    await voice.getByRole('button', { name: 'Play voice message' }).click({ timeout: 60_000 });
    const duration = () => peer.locator('audio[data-voice-player]').evaluate((audio: HTMLAudioElement) => audio.duration);
    await expect.poll(duration, { timeout: 15_000 }).toBeGreaterThan(6);
    expect(await duration()).toBeLessThan(10.5);
    await expect(voice.getByText(/pauses removed/i)).toHaveCount(0);
    await expect(voice.getByRole('button', { name: /pauses/i })).toHaveCount(0);
  } finally {
    await other.close();
  }
});

test('voice messages and 50 / 100 MB files between two accounts, one-to-one and in a group', async ({ page, browser }, info) => {
  test.setTimeout(600_000);
  const alice = account('cfalice');
  const bob = account('cfbob');
  const other = await browser.newContext({ acceptDownloads: true });
  const bodies: { url: string; body: Buffer }[] = [];
  const watch = (request: Request) => { const body = request.postDataBuffer(); if (body) bodies.push({ url: request.url(), body }); };
  page.on('request', watch);
  try {
    const bobPage = await other.newPage();
    bobPage.on('request', watch);
    await signUp(page, alice);
    await signUp(bobPage, bob);
    for (const a of [alice, bob]) { const cli = cliDevice(); await cli.login(a.email); cli.run(['development-entitlement']); }
    await connect(page, bobPage, alice, bob);

    // One-to-one: Alice records a voice message.
    await page.goto('/#chats');
    await page.getByRole('button', { name: 'Start a new chat' }).click();
    await page.getByRole('dialog', { name: 'Say hello to someone' }).getByRole('button', { name: new RegExp(bob.username) }).click();
    await messages(page).waitFor();
    await record(page, 2);
    await bobPage.goto('/#chats');
    await opened(bobPage);
    await bobPage.getByRole('button', { name: new RegExp(`^Open conversation with ${alice.username}`) }).first().click();
    const voice = messages(bobPage).locator('.cf-voice').last();
    await expect(voice).toBeVisible({ timeout: 60_000 });
    // The sender's waveform came inside the encrypted message.
    // The sender's waveform, resampled to the bubble's width (every bar visible, none cut off).
    await expect.poll(() => voice.locator('.cf-bars[data-layer="base"] > span').count()).toBeGreaterThanOrEqual(16);
    // Received on the web without a transcript: a rough one can be made in this browser (the real
    // Whistle WASM and model, built and fetched for this suite; docs/specs/voice-transcription.md
    // "Web"). The fake microphone records a beep: either no speech is found or a rough transcript
    // shows; never "Open the app" (that would mean the transcriber did not load).
    await expect(voice.getByText('No speech found').or(voice.getByText('Rough transcript'))).toBeVisible({ timeout: 120_000 });
    await expect(voice.getByText('Open the app to transcribe')).toHaveCount(0);
    await voice.getByRole('button', { name: 'Play voice message' }).click();
    await expect.poll(() => voice.getByRole('slider').getAttribute('aria-valuenow').then(Number), { timeout: 30_000 }).toBeGreaterThan(0);

    // Files of 50 MB and 100 MB, chunked; Bob downloads the 50 MB one identically.
    const fifty = await bigFile(info.outputPath('fifty.bin'), 50 * 1024 * 1024, 'bin-file fifty');
    const hundred = await bigFile(info.outputPath('hundred.zip'), 100 * 1024 * 1024, 'PK\x03\x04 hundred');
    await page.getByLabel('Choose an attachment').setInputFiles([fifty, hundred]);
    await page.getByRole('button', { name: 'Send', exact: true }).click();
    // Upload progress shows while the chunks go up.
    await expect(messages(page).locator('.cf-upload').last()).toBeVisible();
    await expect(messages(page).locator('.cf-upload')).toHaveCount(0, { timeout: 420_000 });
    const rows = messages(bobPage).locator('.cf-file');
    await expect(rows.filter({ hasText: 'hundred.zip' })).toContainText('100 MB', { timeout: 60_000 });
    await expect(rows.filter({ hasText: 'fifty.bin' })).toContainText('50 MB');
    const pending = bobPage.waitForEvent('download', { timeout: 120_000 });
    await bobPage.getByRole('button', { name: 'Download fifty.bin', exact: true }).click();
    const binaryWarning = bobPage.getByRole('alertdialog', { name: 'Open this file?' });
    await expect(binaryWarning).toContainText('fifty.bin');
    await binaryWarning.getByRole('button', { name: 'Download anyway', exact: true }).click();
    const saved = await pending;
    expect(saved.suggestedFilename()).toBe('fifty.bin');
    const path = (await saved.path())!;
    expect((await stat(path)).size).toBe(50 * 1024 * 1024);
    expect((await readFile(path)).subarray(0, 14).toString()).toBe('bin-file fifty');
    // The archive warns before it is saved.
    await bobPage.getByRole('button', { name: 'Download hundred.zip', exact: true }).click();
    await expect(bobPage.getByRole('alertdialog', { name: 'Open this file?' })).toContainText('is an archive');
    await bobPage.getByRole('alertdialog').getByRole('button', { name: 'Cancel' }).click();

    // Above 100 MB: refused in the composer.
    const tooBig = await bigFile(info.outputPath('too-big.bin'), 100 * 1024 * 1024 + 1, 'x');
    await page.getByLabel('Choose an attachment').setInputFiles(tooBig);
    await expect(page.getByText(/too-big\.bin.*Files can be up to 100 MB/)).toBeVisible();

    // A group: Bob records, Alice plays.
    await page.goto('/#chats');
    await opened(page);
    // The list shows its cached rows before the core has reopened the account (39745d41), and
    // the app remounts once it has: wait for the account (the chooser offers groups to accounts).
    await signedIn(page, alice);
    await expect(page.getByRole('button', { name: new RegExp(`^Open conversation with ${bob.username}`) }).first()).toBeVisible({ timeout: 60_000 });
    await page.getByRole('button', { name: 'Start a new chat' }).click();
    await page.getByRole('dialog', { name: 'Say hello to someone' }).getByRole('button', { name: /New group/ }).click({ timeout: 30_000 });
    const dialog = page.getByRole('dialog', { name: 'New group' });
    await dialog.getByLabel('Group name').fill('Voice notes');
    await dialog.getByRole('button', { name: 'Next' }).click();
    const invite = page.getByRole('dialog', { name: 'Invite people' });
    await invite.getByRole('searchbox').fill(bob.username);
    await invite.getByRole('checkbox', { name: new RegExp(bob.username) }).click();
    await invite.getByRole('button', { name: 'Create group' }).click();
    await expect(page.getByRole('link', { name: 'Group info for Voice notes' })).toBeVisible({ timeout: 60_000 });
    await bobPage.goto('/#chats');
    await opened(bobPage);
    await bobPage.getByRole('button', { name: /^Open conversation with Voice notes, group/ }).first().click({ timeout: 60_000 });
    await messages(bobPage).waitFor();
    await record(bobPage, 1);
    await page.goto('/#chats');
    await opened(page);
    await page.getByRole('button', { name: /^Open conversation with Voice notes, group/ }).first().click();
    await expect(messages(page).locator('.cf-voice').getByRole('button', { name: 'Play voice message' })).toBeVisible({ timeout: 60_000 });

    // Nothing readable left the browsers: no file names, no PDF or ZIP headers, no waveform.
    for (const { url, body } of bodies) {
      for (const marker of ['fifty.bin', 'hundred.zip', 'Voice message.', 'bin-file fifty', 'PK\x03\x04 hundred', '"waveform"'])
        expect(body.includes(Buffer.from(marker)), `${marker} in a request to ${url}`).toBe(false);
    }
  } finally {
    await other.close();
  }
});

test('guests cannot send voice messages or files; where you met shows in Chats and never travels', async ({ browser }) => {
  test.setTimeout(240_000);
  const contexts = [await browser.newContext(), await browser.newContext()];
  // Place lookups (an external map search, mocked here) are the picker's own; everything else is checked.
  await mockPlaces(contexts[1]);
  const benRequests: string[] = [];
  try {
    const [a, b] = await Promise.all(contexts.map((c) => c.newPage()));
    b.on('request', (request) => {
      if (!/overpass-api|photon|nominatim|tile\./.test(request.url())) benRequests.push(request.url() + ' ' + (request.postDataBuffer()?.toString('latin1') ?? ''));
    });
    const ana = guestName('ana'), ben = guestName('ben');
    // The QR answers on both devices (Ana's key registration, Ben's scan and redeem), so a
    // rare failure to open "Where did you meet?" says which step the server refused.
    const qrAnswers: string[] = [];
    for (const [who, page] of [['ana', a], ['ben', b]] as const) {
      page.on('response', async (response) => {
        const path = new URL(response.url()).pathname;
        if (!/\/connections\/(code|qr-keys)/.test(path)) return;
        const body = response.ok() ? '' : ` ${(await response.text().catch(() => '')).slice(0, 200)}`;
        qrAnswers.push(`${who} ${response.request().method()} ${path} ${response.status()}${body}`);
      });
    }
    for (const [page, name] of [[a, ana], [b, ben]] as const) {
      // On the start page someone new sees "Log in" there; the other sections have the profile button.
      await page.goto('/#posts');
      await opened(page);
      await page.getByRole('button', { name: 'Your profile', exact: true }).click();
      await acceptProfileSheet(page, name);
    }
    // Ben scans Ana's connection code; Ana accepts.
    await a.goto('/#people');
    await opened(a);
    await a.getByRole('button', { name: 'Share your profile' }).first().click();
    const qr = a.getByRole('img', { name: 'Your SocialHub connection QR code' });
    await expect(qr).toBeVisible({ timeout: 30_000 });
    const bytes = Buffer.from((await qr.getAttribute('src'))!.split(',')[1], 'base64');
    await a.getByRole('button', { name: 'Close share profile' }).click();
    await b.goto('/#people');
    await opened(b);
    await showToCamera(b, bytes);
    await b.getByRole('button', { name: 'Add contact', exact: true }).click();

    await expect(b.getByRole('dialog', { name: 'Where did you meet?' })).toBeVisible().catch((error: Error) => {
      throw new Error(`${error.message}\nQR requests: ${qrAnswers.join(' | ') || 'none'}`);
    });
    // Where they met, typed (docs/specs/chat-where-met.md): Ben's private note about Ana.
    // After a scan the picker may already be open (it tries the location by itself).
    const addPlace = b.getByRole('button', { name: /Add where you met/ });
    const place = b.getByRole('textbox', { name: 'Where did you meet?' });
    await expect(addPlace.or(place).first()).toBeVisible({ timeout: 15_000 });
    if (await addPlace.isVisible()) await addPlace.click();
    await place.fill('Zebra Loft Testplace');
    await place.press('Enter');
    await b.getByRole('button', { name: 'Save and share' }).click();
    await showToCamera(b, null);
    await a.goto('/#people');


    await a.goto('/#chats');
    await opened(a);
    await a.getByRole('button', { name: 'Start a new chat' }).click();
    await a.getByRole('dialog', { name: 'Say hello to someone' }).getByRole('button', { name: new RegExp(ben) }).click();
    await messages(a).waitFor();
    const mic = a.getByRole('button', { name: 'Record a voice message' });
    // Locked with the reason; a tap offers a free account instead of recording (since e21260ae).
    await expect(mic).toHaveAttribute('aria-describedby', 'composer-attach-hint');
    await expect(a.locator('#composer-attach-hint')).toHaveText('Sign up to send voice messages and files');
    const accountSheet = a.getByRole('dialog', { name: 'SocialHub account' });
    await mic.click();
    await expect(accountSheet.getByText('Sign up to send voice messages and files')).toBeVisible();
    await expect(a.getByRole('timer', { name: 'Recording time' })).toHaveCount(0);
    await accountSheet.getByRole('button', { name: 'Close', exact: true }).click();
    await expect(accountSheet).toHaveCount(0);
    await a.locator(".composer-action-toggle").click();
    await a.getByRole('button', { name: 'Add attachment', exact: true }).click();
    await expect(accountSheet.getByText('Sign up to send voice messages and files')).toBeVisible();
    await accountSheet.getByRole('button', { name: 'Close', exact: true }).click();

    // Ben's chat search finds Ana by where they met; the row shows only the name and the last
    // message (a4fd94a26, 16 Dec 2026). The headers show only the names.
    await b.goto('/#chats');
    await opened(b);
    const benRow = b.getByRole('button', { name: new RegExp(`^Open conversation with ${ana}`) }).first();
    await expect(benRow).toBeVisible({ timeout: 60_000 });
    await expect(benRow).not.toContainText('Zebra Loft');
    await benRow.click();
    await expect(b.locator('.chat-header').last().locator('.partner strong')).toHaveText(ana);
    await b.goto('/#chats');
    await opened(b);
    await b.getByRole('button', { name: 'Search and filter', exact: true }).press('Control+f');
    await b.getByRole('textbox', { name: 'Search chats', exact: true }).or(b.getByRole('searchbox', { name: 'Search chats', exact: true })).fill('Zebra Loft');
    await expect(b.locator('.chat-item').filter({ hasText: ana })).toBeVisible();
    await expect(a.locator('.chat-header').last().locator('.partner strong')).toHaveText(ben);
    expect(benRequests.filter((r) => /Zebra Loft|Zebra%20Loft|Zebra\+Loft/.test(r))).toEqual([]);
  } finally {
    for (const c of contexts) await c.close();
  }
});

test('recipient sees encrypted PDF, DOCX and XLSX previews and a rasterized SVG', async ({ page, browser }, info) => {
  test.setTimeout(240_000);
  const caption = proofCaptions(info);
  const proof = process.env.SOCIALHUB_EXPORT_PROOF === '1';
  const size = { width: 390, height: 844 };
  const alice = account('docsender');
  const bob = account('docrecipient');
  const other = await browser.newContext({
    viewport: size, isMobile: true, hasTouch: true,
    ...(proof ? { recordVideo: { dir: info.outputPath('recipient-video'), size } } : {}),
  });
  const recipient = await other.newPage();
  const requests: string[] = [];
  const recipientCaption = proofCaptions(info, 'recipient');
  const recipientChunks = new Set<string>();
  await page.addInitScript(() => {
    Object.defineProperty(globalThis, "Summarizer", { value: { availability: async () => "available", create: async () => ({
      summarize: async () => "The synthetic workshop starts at ten.", destroy() {},
    }) } });
  });
  recipient.on('request', (request) => {
    if (request.method() === 'GET' && /\/media\/[^/]+\/chunks\/\d+/.test(request.url())) recipientChunks.add(request.url());
  });
  for (const tab of [page, recipient]) tab.on('request', (request) => {
    requests.push(request.url(), request.postDataBuffer()?.toString('latin1') ?? '');
  });
  try {
    await signUp(page, alice);
    await signUp(recipient, bob);
    for (const account of [alice, bob]) {
      const cli = cliDevice();
      await cli.login(account.email);
      cli.run(['development-entitlement']);
    }
    await connect(page, recipient, alice, bob);
    await page.goto('/#chats');
    await page.getByRole('button', { name: 'Start a new chat' }).click();
    await page.getByRole('dialog', { name: 'Say hello to someone' }).getByRole('button', { name: new RegExp(bob.username) }).click();
    await messages(page).waitFor();
    caption.begin();
    await page.getByLabel('Choose an attachment').setInputFiles([...documentFiles, svgFile]);
    const composer = page.getByRole('dialog', { name: /^Send to/ });
    await expect(composer.getByRole('img', { name: 'Photo preview' })).toBeVisible();
    await composer.getByRole('button', { name: 'Send', exact: true }).click();
    caption.endStep('Send files with previews generated on the sending device.');
    // A PDF is summarised only on request; the summary is shared end-to-end encrypted with the chat.
    const sent = messages(page).locator('.chat-message-row').filter({ has: page.locator('[data-pdf-preview]') }).last();
    await expect(sent).toHaveAttribute('data-message-id', /.+/, { timeout: 60_000 });
    // While the files upload, the menu offers only Delete: open it again until Summarize is there.
    const menu = page.locator('.chat-message-menu');
    await expect(async () => {
      if (await menu.count()) await page.keyboard.press('Escape');
      await sent.click({ button: 'right' });
      await expect(menu.getByRole('button', { name: 'Summarize' })).toBeVisible({ timeout: 2_000 });
    }).toPass({ timeout: 90_000 });
    await menu.getByRole('button', { name: 'Summarize' }).click();
    await expect(sent).toContainText('The synthetic workshop starts at ten.', { timeout: 60_000 });
    caption.endStep('Summarize the PDF on this device; the summary goes to the chat, encrypted.');
    await recipient.goto('/#chats');
    await opened(recipient);
    await recipient.getByRole('button', { name: new RegExp(`^Open conversation with ${alice.username}`) }).first().click();
    const log = messages(recipient);
    recipientCaption.begin();
    const viewer = recipient.getByRole('dialog', { name: 'Fullscreen chat media' });
    for (const { name } of documentFiles) {
      const file = log.getByRole('button', { name: new RegExp(`^Open ${name}`) });
      const row = file.locator('..');
      const thumbnail = row.locator('.cf-document-thumb');
      await expect(thumbnail).toBeVisible({ timeout: 60_000 });
      await expect.poll(() => thumbnail.evaluate((image: HTMLImageElement) => image.naturalWidth)).toBeGreaterThan(0);
      if (name.endsWith('.pdf')) {
        await expect(file).toContainText('2 pages');
        await expect(row).toContainText('The synthetic workshop starts at ten.');
        expect(await thumbnail.evaluate((image: HTMLImageElement) => image.naturalHeight)).toBeGreaterThanOrEqual(900);
        expect(await thumbnail.evaluate((image) => image.clientWidth / image.closest('.cf-file')!.clientWidth)).toBeGreaterThan(0.98);
        expect(await thumbnail.evaluate((image) => image.getBoundingClientRect().bottom))
          .toBeLessThanOrEqual((await file.boundingBox())!.y);
        if (proof) {
          const notice = recipient.getByRole('button', { name: 'OK', exact: true });
          if (await notice.isVisible()) await notice.click();
          await row.evaluate((element) => element.scrollIntoView({ block: 'center' }));
          await recipient.screenshot({ path: info.outputPath('recipient-file-card.png') });
        }
        recipientCaption.endStep('The recipient sees page one and the summary before opening the PDF.');
      }
      const beforeOpen = recipientChunks.size;
      await file.click();
      await expect(viewer.getByRole('img', { name: name.endsWith('.pdf') ? `${name}, page 1` : `Preview of ${name}` })).toBeVisible();
      if (name.endsWith('.pdf')) {
        expect(recipientChunks.size).toBeGreaterThan(beforeOpen);
        if (proof) await recipient.screenshot({ path: info.outputPath('recipient-pdf.png') });
        const canvas = viewer.getByRole('img', { name: `${name}, page 1` });
        const fitted = await canvas.evaluate((element: HTMLCanvasElement) => element.width);
        await canvas.dblclick();
        await expect.poll(() => canvas.evaluate((element: HTMLCanvasElement) => element.width)).toBeGreaterThan(fitted * 1.8);
        if (proof) await recipient.screenshot({ path: info.outputPath('recipient-pdf-zoom.png') });
        await viewer.getByRole('button', { name: 'Next page' }).click();
        await expect(viewer.getByRole('img', { name: `${name}, page 2` })).toBeVisible();
        recipientCaption.endStep('Open the original, zoom in, then use the arrow to turn the page.');
      }
      const download = recipient.waitForEvent('download');
      await viewer.getByRole('button', { name: 'Download', exact: true }).click();
      expect((await download).suggestedFilename()).toBe(name);
      await viewer.getByRole('button', { name: 'Close fullscreen media' }).click();
      await expect(viewer).toHaveCount(0);
    }
    await log.locator('.cm-grid .cm-tile').last().click();
    const raster = viewer.getByRole('img', { name: /Workshop sign/ });
    await expect(raster).toBeVisible();
    const download = recipient.waitForEvent('download');
    await viewer.getByRole('button', { name: 'Download', exact: true }).click();
    expect((await download).suggestedFilename()).toMatch(/Workshop sign\.(webp|png)$/);
    if (proof) await recipient.screenshot({ path: info.outputPath('recipient-svg.png') });
    expect(requests.some((value) => /svg-preview-marker|synthetic test marker|Workshop agenda\.docx|Workshop supplies\.xlsx|The synthetic workshop starts at ten|%PDF-1\.4/.test(value))).toBe(false);
  } finally {
    await caption.save();
    await recipientCaption.save();
    await other.close();
  }
});
