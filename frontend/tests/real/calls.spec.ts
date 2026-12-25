/**
 * One-to-one voice calls against the real server, the WASM core and a real TURN relay
 * (coturn in the E2B sandbox; docs/specs/calls.md). Chromium plays its fake microphone.
 *
 * - People connected remotely (not met in person) are always relayed: both browsers send only
 *   relay candidates and the selected pair is a relay pair (the TURN-only path).
 * - Every audio frame that arrives is end-to-end encrypted: frames tapped in the receiving
 *   worker, exactly as the relay delivered them, open with the sender's derived key in the
 *   Rust reference (`socialhub-crypto call_frame_open`) and with no other key.
 * - Signalling never reaches the server in plaintext: no SDP, candidates or fingerprints in
 *   any request.
 * - Ringing on two devices (the other device stops ringing once one answers), the same security
 *   code on both sides, decline, missed, and the history lines.
 * - An ended call has no screen: it closes at once (owner, 16 Dec 2026); an unanswered outgoing
 *   call leaves the "Leave a voice message" prompt in the chat. Only network failures keep it.
 */
import { chromium, expect, test, type Browser, type Page, type Request } from '@playwright/test';
import { spawnSync } from 'node:child_process';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { API_URL } from '../../playwright.real.config';
import { inNewLook } from '../refined';
import { closeSettings, openSettings } from '../settings';
import { proofCaptions } from './proof';
import { acceptProfileSheet, account, enrollAuthenticator, guestName, logIn, openAccount, opened, showToCamera, signUp, type Account, entitle } from './backend';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../..');
const CRYPTO = path.join(root, 'target/debug/socialhub-crypto');
const LONG = { timeout: 45_000 };
const messages = (page: Page) => page.getByRole('log', { name: 'Messages' });
const callScreen = (page: Page) => page.getByRole('dialog', { name: /^Call with / });
const incoming = (page: Page) => page.getByRole('alertdialog');
/** The compact "Leave a message" prompt the chat keeps after an unanswered outgoing call. */
const leavePrompt = (page: Page) => page.locator('.call-leave-prompt');
/** The call ended on this page: its screen closes at once, without "Call ended". */
const closed = (page: Page) => expect(callScreen(page)).toHaveCount(0, LONG);
const MARKERS = ['v=0', 'a=fingerprint', 'candidate:', 'a=ice-ufrag', 'a=ice-pwd', 'IN IP4', 'typ relay', 'typ host'];

async function context(browser: Browser) {
  return browser.newContext({ permissions: ['microphone', 'geolocation', 'camera'] });
}
/** Every request body the pages send to the API. */
function record(pages: Page[]) {
  const seen: { url: string; body: string }[] = [];
  const keep = (req: Request) => {
    if (req.url().startsWith(API_URL) || req.url().includes('/api/')) seen.push({ url: req.url(), body: req.postData() ?? '' });
  };
  for (const p of pages) p.on('request', keep);
  return seen;
}
async function connectRemotely(sender: Page, recipient: Page, a: Account, b: Account) {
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
async function connectByQr(owner: Page, friend: Page, friendName: string) {
  await owner.getByRole('button', { name: 'Share your profile' }).first().click();
  const qr = owner.getByRole('img', { name: 'Your SocialHub connection QR code' });
  await expect(qr).toBeVisible({ timeout: 30_000 });
  const png = Buffer.from((await qr.getAttribute('src'))!.split(',')[1], 'base64');
  await friend.goto('/#people');
  await opened(friend);
  await showToCamera(friend, png);
  await friend.getByRole('button', { name: 'Add contact', exact: true }).click();

  await acceptProfileSheet(friend, friendName);
  await friend.getByRole('dialog', { name: 'Where did you meet?' }).getByRole('button', { name: 'Skip', exact: true }).click();
  await showToCamera(friend, null);
  await owner.goto('/#people');
}
async function startChat(page: Page, name: string) {
  await page.goto('/#chats');
  await page.getByRole('button', { name: 'Start a new chat' }).click();
  await page.getByRole('dialog', { name: 'Say hello to someone' }).getByRole('button', { name: new RegExp(name) }).click({ timeout: 30_000 });
  await messages(page).waitFor();
  await page.getByRole('textbox', { name: 'Message', exact: true }).fill('Can I call you?');
  await page.getByRole('button', { name: 'Send', exact: true }).click();
  await expect(messages(page).getByText('Can I call you?')).toBeVisible();
}
async function openChat(page: Page, name: string) {
  await page.goto('/#chats');
  await page.getByRole('button', { name: new RegExp(`^Open conversation with ${name}`) }).first().click(LONG);
  await messages(page).waitFor();
}
type Hook = {
  tap(count: number): void;
  taps: { participant: string; kind: string; frameType: string | null; frame: string }[];
  stats(): Promise<Record<string, unknown>[]>;
  keys(): Promise<{ me: string; peer: string; media: Record<string, string> } | null>;
  counts(): Promise<Record<string, number>>;
};
const hook = <T>(page: Page, run: (h: Hook) => T | Promise<T>) =>
  page.evaluate(`(${run.toString()})(window.__socialhubCalls)`) as Promise<T>;

/** Local candidate types this page gathered, and the type of the selected pair's local side. */
async function candidates(page: Page) {
  const stats = await hook(page, (h) => h.stats());
  const local = stats.filter((s) => s.type === 'local-candidate').map((s) => String(s.candidateType));
  const transport = stats.find((s) => s.type === 'transport' && s.selectedCandidatePairId);
  const pair = stats.find((s) => s.id === transport?.selectedCandidatePairId) ?? stats.find((s) => s.type === 'candidate-pair' && s.nominated && s.state === 'succeeded');
  const selected = stats.find((s) => s.id === pair?.localCandidateId)?.candidateType;
  return { local, selected: selected ? String(selected) : null };
}
function openFrame(material: string, frame: string, header = 1) {
  const r = spawnSync(CRYPTO, { input: JSON.stringify({ op: 'call_frame_open', material, header, frame }), encoding: 'utf8' });
  return r.status === 0 ? (JSON.parse(r.stdout) as { frame: string; key_index: number }) : null;
}

test('remote connections: ring on two devices, answered elsewhere, relay only, encrypted frames, same code, history', async ({ browser }, info) => {
  test.setTimeout(360_000);
  const captions = proofCaptions(info);
  const alice = account('calla');
  const bob = account('callb');
  const contexts = await Promise.all([context(browser), context(browser), context(browser)]);
  try {
    const [caller, callee, calleePhone] = await Promise.all(contexts.map((c) => c.newPage()));
    await signUp(caller, alice);
    await signUp(callee, bob);
    for (const a of [alice, bob]) {
      await entitle(a);
    }
    await connectRemotely(caller, callee, alice, bob);
    await logIn(calleePhone, bob, await enrollAuthenticator(callee));
    await startChat(caller, bob.username);
    captions.endStep('Alice and Bob connected remotely (never met in person); Bob has a laptop and a phone.');

    const wire = record([caller, callee, calleePhone]);
    await openChat(callee, alice.username);
    await calleePhone.goto('/#chats');
    await opened(calleePhone);
    await caller.getByRole('button', { name: `Call ${bob.username}` }).click();
    await expect(callScreen(caller)).toBeVisible();
    // Both of Bob's devices ring; Alice hears "Ringing…" once one of them has the call.
    await expect(incoming(callee)).toBeVisible(LONG);
    await expect(incoming(calleePhone)).toBeVisible(LONG);
    await expect(incoming(callee)).toContainText(alice.username);
    await expect(callScreen(caller).getByRole('status')).toHaveText('Ringing…', LONG);
    // The bottom tab bar hides while the incoming sheet is up.
    await expect(callee.locator('html.call-open')).toHaveCount(1);
    captions.endStep('Alice calls; both of Bob’s devices ring.');

    await hook(callee, (h) => h.tap(40));
    await callee.getByRole('button', { name: `Accept call from ${alice.username}` }).click();
    // The phone stops ringing: its incoming sheet closes, no call screen opens there.
    await expect(incoming(calleePhone)).toHaveCount(0, LONG);
    await expect(callScreen(calleePhone)).toHaveCount(0);
    await expect(callScreen(callee).getByRole('status')).toHaveText(/^0:\d\d$/, LONG);
    await expect(callScreen(caller).getByRole('status')).toHaveText(/^0:\d\d$/, LONG);
    captions.endStep('Bob answers on the laptop; the phone stops ringing.');

    // The same security code on both sides, behind ••• → Verify encryption.
    const code = (page: Page) => callScreen(page).getByRole('group', { name: /^Security code:/ });
    for (const page of [caller, callee]) {
      await expect(code(page)).toHaveCount(0);
      await callScreen(page).getByRole('button', { name: 'Call options' }).click(LONG);
      await callScreen(page).getByRole('menuitem', { name: 'Verify encryption' }).click();
      await expect(code(page)).toBeVisible(LONG);
    }
    expect(await code(caller).getAttribute('aria-label')).toBe(await code(callee).getAttribute('aria-label'));
    await expect(callScreen(caller).getByText('Relayed · your IP address is hidden')).toBeVisible(LONG);
    captions.endStep('Both show the same four emoji; the call goes through the relay.');

    // TURN-only: neither browser gathered or used anything but relay candidates.
    for (const page of [caller, callee]) {
      const c = await candidates(page);
      expect(c.local.length).toBeGreaterThan(0);
      expect(new Set(c.local)).toEqual(new Set(['relay']));
      expect(c.selected).toBe('relay');
    }

    // Frames as they arrived from the relay: encrypted with Alice's key, and only that key.
    await expect.poll(async () => (await hook(callee, (h) => h.taps.length)), LONG).toBeGreaterThanOrEqual(20);
    const keys = (await hook(callee, (h) => h.keys()))!;
    const taps = await hook(callee, (h) => h.taps);
    for (const tap of taps.slice(0, 20)) {
      expect(tap.participant).toBe(keys.peer);
      const bytes = Buffer.from(tap.frame, 'base64');
      expect(bytes[bytes.length - 2]).toBe(12);
      const opened = openFrame(keys.media[keys.peer], tap.frame);
      expect(opened, 'opens with the sender’s key').not.toBeNull();
      expect(openFrame(keys.media[keys.me], tap.frame), 'not with any other key').toBeNull();
      const plain = Buffer.from(opened!.frame, 'base64');
      expect(bytes.length).toBe(plain.length + 16 + 12 + 2);
      // Only the Opus TOC byte travels in the clear.
      expect(bytes[0]).toBe(plain[0]);
      if (plain.length > 8) expect(bytes.subarray(1, plain.length).equals(plain.subarray(1))).toBe(false);
    }
    captions.endStep('Every audio frame from the relay is end-to-end encrypted.');

    // Mute, minimise to the header's compact control, back, hang up.
    await callScreen(caller).getByRole('button', { name: 'Mute' }).click();
    await expect(callScreen(caller).getByRole('button', { name: 'Unmute' })).toHaveAttribute('aria-pressed', 'true');
    await callScreen(caller).getByRole('button', { name: 'Minimise call' }).click();
    const pip = caller.getByRole('group', { name: `Call with ${bob.username}` });
    await expect(pip).toBeVisible();
    await expect(caller.locator('html.call-open')).toHaveCount(0);
    await pip.getByRole('button', { name: /^Return to the call, / }).click();
    await callScreen(caller).getByRole('button', { name: 'End call' }).click();
    await closed(callee);
    await closed(caller);
    // One card per call (Marco, 13 Dec 2026): kind, start time and length; no "started" line.
    const ended = /^Voice call · \d{1,2}:\d{2}(?:\s?[AP]M)? · \d+ (?:s|min)/;
    await expect(messages(callee).locator('[data-component="CallCard"] .call-card-head').filter({ hasText: ended })).toBeVisible(LONG);
    await expect(messages(callee).getByText('Voice call started')).toHaveCount(0);
    await openChat(caller, bob.username);
    await expect(messages(caller).locator('[data-component="CallCard"] .call-card-head').filter({ hasText: ended })).toBeVisible(LONG);
    // A system line in the history, not a button (owner correction, 30 Nov 2026).
    await expect(messages(caller).getByRole('button', { name: /voice call/i })).toHaveCount(0);
    captions.endStep('Hang up: both chats show “Voice call” with its length.');

    // Nothing readable about the call went to the server.
    const calls = wire.filter((r) => r.url.includes('/calls'));
    expect(calls.some((r) => r.url.includes('/signals') && r.body)).toBe(true);
    for (const r of wire) for (const m of MARKERS) expect(r.body, `${r.url} sent ${m}`).not.toContain(m);
  } finally {
    await Promise.all(contexts.map((c) => c.close()));
  }
});

test('met in person: direct voice and video keep flowing without the signaling API', async ({ browser }) => {
  test.setTimeout(180_000);
  const accountOwner = account('direct');
  const friendName = guestName('directfriend');
  const contexts = await Promise.all([context(browser), context(browser)]);
  const api = /\/api(?:\/|$)/;

  async function inbound(page: Page) {
    const stats = await hook(page, (h) => h.stats());
    const transport = stats.find((s) => s.type === 'transport' && s.selectedCandidatePairId);
    const pair = stats.find((s) => s.id === transport?.selectedCandidatePairId);
    const candidateTypes = [pair?.localCandidateId, pair?.remoteCandidateId]
      .map((id) => stats.find((s) => s.id === id)?.candidateType);
    const received = (kind: string) => stats.filter((s) => s.type === 'inbound-rtp' && s.kind === kind)
      .reduce((sum, s) => sum + Number(s.packetsReceived ?? 0), 0);
    return { candidateTypes, audio: received('audio'), video: received('video') };
  }

  try {
    const [owner, friend] = await Promise.all(contexts.map((c) => c.newPage()));
    await signUp(owner, accountOwner);
    await connectByQr(owner, friend, friendName);
    await startChat(friend, accountOwner.username);
    await openChat(owner, friendName);
    await owner.getByRole('button', { name: `Call ${friendName}` }).click();
    await friend.getByRole('button', { name: `Accept call from ${accountOwner.username}` }).click(LONG);
    const direct = (type: unknown) => type === 'host' || type === 'srflx' || type === 'prflx';
    for (const page of [owner, friend]) {
      await expect(callScreen(page).getByRole('status')).toHaveText(/^0:\d\d$/, LONG);
      await expect.poll(async () => {
        const stats = await inbound(page);
        return stats.candidateTypes.every(direct) && stats.audio > 0;
      }, LONG).toBe(true);
      await callScreen(page).getByRole('button', { name: 'Turn camera on' }).click();
    }
    for (const page of [owner, friend]) {
      await expect.poll(async () => (await inbound(page)).video, LONG).toBeGreaterThan(0);
    }

    // Drop all application API requests after negotiation. The two peer connections still
    // exchange audio and video, even while the call's normal signaling polls fail.
    let blocked = 0;
    await Promise.all(contexts.map((c) => c.route(api, (route) => { blocked += 1; return route.abort(); })));
    const pages = [owner, friend];
    const before = await Promise.all(pages.map(inbound));
    await expect.poll(() => blocked, LONG).toBeGreaterThan(0);
    await expect.poll(async () => {
      const after = await Promise.all(pages.map(inbound));
      return after.every((stats, i) => stats.candidateTypes.every(direct)
        && stats.audio > before[i].audio && stats.video > before[i].video);
    }, LONG).toBe(true);
    await Promise.all(contexts.map((c) => c.unroute(api)));
    await callScreen(owner).getByRole('button', { name: 'End call' }).click();
    // Hanging up reaches the other side once the API is back: both screens close.
    await closed(friend);
    await closed(owner);
  } finally {
    await Promise.all(contexts.map((c) => c.close()));
  }
});

test('met in person: decline, missed, and "Always relay" hides the address', async ({ browser }, info) => {
  test.setTimeout(300_000);
  const captions = proofCaptions(info);
  const a = account('callc');
  const friendName = guestName('frnd');
  const contexts = await Promise.all([context(browser), context(browser)]);
  try {
    const [owner, friend] = await Promise.all(contexts.map((c) => c.newPage()));
    await signUp(owner, a);
    await connectByQr(owner, friend, friendName);
    await startChat(friend, a.username);
    await openChat(owner, friendName);
    captions.endStep('An account and a guest who met in person (QR).');

    // Decline.
    await owner.getByRole('button', { name: `Call ${friendName}` }).click();
    await friend.getByRole('button', { name: `Decline call from ${a.username}` }).click(LONG);
    await closed(owner);
    await expect(messages(owner).locator('[data-system="call"]').filter({ hasText: 'Declined voice call' })).toBeVisible(LONG);
    // The screen closes at once; the chat keeps "Leave a voice message" and Close (FaceTime;
    // docs/specs/calls.md "Leave a message").
    await expect(leavePrompt(owner).getByRole('button', { name: 'Leave a voice message' })).toBeVisible(LONG);
    captions.endStep('The guest declines; the chat says so and offers a voice message.');
    await leavePrompt(owner).getByRole('button', { name: 'Close' }).click();
    await expect(leavePrompt(owner)).toHaveCount(0);

    // Missed: nobody answers within the ring time (12 s in the test stack).
    await owner.getByRole('button', { name: `Call ${friendName}` }).click();
    await expect(incoming(friend)).toBeVisible(LONG);
    await expect(callScreen(owner)).toHaveCount(0, { timeout: 60_000 });
    await expect(incoming(friend)).toHaveCount(0, LONG);
    await expect(leavePrompt(owner).getByRole('button', { name: 'Leave a voice message' })).toBeVisible(LONG);
    await openChat(friend, a.username);
    await expect(messages(friend).locator('[data-system="call"].missed').filter({ hasText: 'Missed voice call' })).toBeVisible(LONG);
    captions.endStep('Nobody answers: “Missed voice call” for the guest.');

    // "Always relay" on: even someone met in person never learns the owner's address.
    await leavePrompt(owner).getByRole('button', { name: 'Close' }).click();
    await expect(leavePrompt(owner)).toHaveCount(0);
    await openSettings(owner, 'Privacy and security');
    // The refined page keeps the switch in the sheet of its Calls row.
    if (await inNewLook(owner)) await owner.getByTestId('calls-row').click();
    await owner.getByRole('switch', { name: /^Always relay calls/ }).check();
    await owner.keyboard.press('Escape');
    // On a phone Settings covers the chats until it is closed itself.
    await closeSettings(owner);
    await openChat(owner, friendName);
    await owner.getByRole('button', { name: `Call ${friendName}` }).click();
    await friend.getByRole('button', { name: `Accept call from ${a.username}` }).click(LONG);
    await expect(callScreen(owner).getByRole('status')).toHaveText(/^0:\d\d$/, LONG);
    const c = await candidates(owner);
    expect(new Set(c.local)).toEqual(new Set(['relay']));
    await callScreen(friend).getByRole('button', { name: 'End call' }).click();
    await closed(owner);
    captions.endStep('With “Always relay”, only relay addresses leave the device.');

    // Owner, 30 Nov 2026: a connected guest and account have the same calls: voice and video,
    // in either direction (this used to refuse video with "You can only call people you’re
    // connected with").
    for (const [caller, callee, calleeName, callerName] of [[friend, owner, a.username, friendName], [owner, friend, friendName, a.username]] as const) {
      await expect(callScreen(owner)).toHaveCount(0, LONG);
      await expect(callScreen(friend)).toHaveCount(0, LONG);
      await openChat(caller, calleeName);
      await caller.getByRole('button', { name: `Call ${calleeName}` }).click({ button: "right" });
      await callee.getByRole('button', { name: `Accept video call from ${callerName}` }).click(LONG);
      await expect(callScreen(caller).getByRole('status')).toHaveText(/^0:\d\d$/, LONG);
      await expect(callScreen(callee).getByRole('status')).toHaveText(/^0:\d\d$/, LONG);
      await expect(callScreen(caller).getByRole('button', { name: 'Turn camera off' })).toBeVisible();
      await expect(callScreen(callee).getByLabel(`${callerName}’s camera`)).toBeVisible(LONG);
      await expect(callScreen(caller).getByText(/only call people/)).toHaveCount(0);
      await callScreen(caller).getByRole('button', { name: 'End call' }).click();
      await closed(callee);
    }
    captions.endStep('The guest and the account video call each other, both ways.');
  } finally {
    await Promise.all(contexts.map((c) => c.close()));
  }
});

test('video: encrypted camera and screen frames, camera off and on, a shared screen, history lines', async ({ browser: _browser }, info) => {
  test.setTimeout(360_000);
  const captions = proofCaptions(info);
  // Chromium's fake camera (a moving test pattern) and microphone; no screen picker in headless
  // Chromium, so the shared "screen" is a canvas stream handed to the call through a test hook.
  const browser = await chromium.launch({ args: ['--use-fake-ui-for-media-stream', '--use-fake-device-for-media-stream'] });
  const alice = account('vida');
  const bob = account('vidb');
  const contexts = await Promise.all([context(browser), context(browser)]);
  try {
    const [caller, callee] = await Promise.all(contexts.map((c) => c.newPage()));
    await signUp(caller, alice);
    await signUp(callee, bob);
    for (const a of [alice, bob]) {
      await entitle(a);
    }
    await connectRemotely(caller, callee, alice, bob);
    await startChat(caller, bob.username);
    await openChat(callee, alice.username);
    captions.endStep('Two accounts, connected remotely (relay only).');

    await caller.getByRole('button', { name: `Call ${bob.username}` }).click({ button: "right" });
    await expect(callScreen(caller).getByLabel('Your camera')).toBeVisible(LONG);
    await hook(callee, (h) => h.tap(160));
    await callee.getByRole('button', { name: `Accept video call from ${alice.username}` }).click(LONG);
    await expect(callScreen(caller).getByRole('status')).toHaveText(/^0:\d\d$/, LONG);
    await expect(callScreen(callee).getByRole('status')).toHaveText(/^0:\d\d$/, LONG);
    // Both see the other's camera playing.
    for (const [page, other] of [[caller, bob], [callee, alice]] as const) {
      const remote = callScreen(page).getByLabel(`${other.username}’s camera`);
      await expect(remote).toBeVisible(LONG);
      await expect.poll(() => remote.evaluate((v: HTMLVideoElement) => v.videoWidth), LONG).toBeGreaterThan(0);
    }
    // Both directions decode real pictures: key frames open, nothing fails to decrypt, and the
    // decoders keep up (a dropped key frame would leave the other side decoding garbage).
    await caller.waitForTimeout(6000);
    for (const page of [caller, callee]) {
      const counts = await hook(page, (h) => h.counts());
      const inbound = (await hook(page, (h) => h.stats())).filter((e) => e.type === 'inbound-rtp' && e.kind === 'video');
      const decoded = inbound.reduce((n, e) => n + Number(e.framesDecoded ?? 0), 0);
      const keyDecoded = inbound.reduce((n, e) => n + Number(e.keyFramesDecoded ?? 0), 0);
      console.log(`${page === caller ? 'caller' : 'callee'} frames ${JSON.stringify(counts)} decoded ${decoded} (key ${keyDecoded}) pli ${inbound.map((e) => e.pliCount).join(',')}`);
      expect(counts['receive:video:key:fail'] ?? 0, 'no key frame fails to decrypt').toBe(0);
      expect(counts['receive:video:delta:fail'] ?? 0, 'no delta frame fails to decrypt').toBe(0);
      expect(counts['receive:video:key:ok'] ?? 0).toBeGreaterThan(0);
      expect(keyDecoded).toBeGreaterThan(0);
      expect(decoded).toBeGreaterThan(60);
    }
    captions.endStep('A video call: both cameras, encrypted end to end.');

    // Camera frames as the relay delivered them: VP8, encrypted with Alice's key only.
    await expect.poll(async () => (await hook(callee, (h) => h.taps.filter((t) => t.kind === 'video').length)), LONG).toBeGreaterThanOrEqual(10);
    const keys = (await hook(callee, (h) => h.keys()))!;
    const video = (await hook(callee, (h) => h.taps)).filter((t) => t.kind === 'video').slice(0, 10);
    for (const tap of video) {
      const header = tap.frameType === 'key' ? 10 : 3;
      expect(openFrame(keys.media[keys.peer], tap.frame, header), 'opens with the sender’s key').not.toBeNull();
      expect(openFrame(keys.media[keys.me], tap.frame, header), 'not with any other key').toBeNull();
    }
    expect(video.some((t) => t.frameType === 'key')).toBe(true);

    // Camera off: Bob no longer sees Alice's camera; on again: back.
    await callScreen(caller).getByRole('button', { name: 'Turn camera off' }).click();
    await expect(callScreen(callee).getByLabel(`${alice.username}’s camera`)).toHaveCount(0, LONG);
    await callScreen(caller).getByRole('button', { name: 'Turn camera on' }).click();
    await expect(callScreen(callee).getByLabel(`${alice.username}’s camera`)).toBeVisible(LONG);
    // The other direction (owner, 12 Dec 2026: turning the camera on mid-call on the answering
    // side crashed the app): Bob's camera off, then on again; Alice sees it play again.
    await callScreen(callee).getByRole('button', { name: 'Turn camera off' }).click();
    await expect(callScreen(caller).getByLabel(`${bob.username}’s camera`)).toHaveCount(0, LONG);
    await callScreen(callee).getByRole('button', { name: 'Turn camera on' }).click();
    const back = callScreen(caller).getByLabel(`${bob.username}’s camera`);
    await expect(back).toBeVisible(LONG);
    await expect.poll(() => back.evaluate((v: HTMLVideoElement) => v.videoWidth), LONG).toBeGreaterThan(0);
    // The encoders adapt to a poor connection: lower bitrate and resolution.
    await caller.evaluate(() => (window as unknown as { __socialhubCalls: { adapt(b: number): Promise<void> } }).__socialhubCalls.adapt(200_000));
    const enc = await caller.evaluate(() => (window as unknown as { __socialhubCalls: { encodings(): { camera: RTCRtpEncodingParameters | null } } }).__socialhubCalls.encodings());
    expect(enc.camera?.maxBitrate).toBe(180_000);
    expect(enc.camera?.scaleResolutionDownBy).toBe(4);
    captions.endStep('Camera off and on; poorer bandwidth lowers the video quality.');

    // Screen sharing: Alice shares, Bob sees it full size; "You are sharing your screen" on Alice's side.
    await caller.evaluate(() => {
      (window as unknown as { __socialhubTestScreen: () => MediaStream }).__socialhubTestScreen = () => {
        const canvas = Object.assign(document.createElement('canvas'), { width: 1280, height: 720 });
        const c = canvas.getContext('2d')!;
        let n = 0;
        setInterval(() => { c.fillStyle = n++ % 2 ? '#fff' : '#eee'; c.fillRect(0, 0, 1280, 720); c.fillStyle = '#222'; c.font = '48px sans-serif'; c.fillText(`Shared screen ${n}`, 80, 120); }, 100);
        return canvas.captureStream(10);
      };
    });
    // Phones and tablets can't share their screen: no button there (screenShareSupport).
    if (await caller.evaluate(() => /iPhone|iPad|Android/i.test(navigator.userAgent))) {
      await expect(callScreen(caller).getByRole('button', { name: 'Share your screen' })).toHaveCount(0);
    } else {
      await callScreen(caller).getByRole('button', { name: 'Share your screen' }).click();
      await expect(callScreen(caller).getByText('You are sharing your screen')).toBeVisible();
      const shared = callScreen(callee).locator('.call-zoom');
      await expect(shared).toHaveAccessibleName(new RegExp(`${alice.username}’s shared screen`), LONG);
      await expect.poll(() => shared.locator('video').evaluate((v: HTMLVideoElement) => v.videoWidth), LONG).toBe(1280);
      await callScreen(callee).getByRole('button', { name: 'Zoom in' }).click();
      await expect(shared).toHaveAttribute('data-scale', '1.50');
      captions.endStep('Alice shares her screen; Bob sees it full size and zooms in.');
      await callScreen(caller).getByRole('button', { name: 'Stop sharing your screen' }).click();
      await expect(shared).toHaveCount(0, LONG);
    }

    await callScreen(caller).getByRole('button', { name: 'End call' }).click();
    // Both screens close at once (owner, 16 Dec 2026), without Close.
    for (const page of [callee, caller]) await closed(page);
    captions.endStep('Ended: both screens close at once.');
    for (const [name, page] of [['caller', caller], ['callee', callee]] as const) {
      const lines = await messages(page).locator('[data-system="call"]').allTextContents().catch(() => ['(no log)']);
      console.log(`${name} records ${JSON.stringify(await page.evaluate(() => (window as unknown as { __socialhubCalls: { records: unknown } }).__socialhubCalls.records))} lines ${JSON.stringify(lines)} url ${page.url()}`);
    }
    for (const page of [callee, caller]) {
      await expect(messages(page).locator('[data-component="CallCard"] .call-card-head').filter({ hasText: /^Video call · \d{1,2}:\d{2}(?:\s?[AP]M)? · \d+ (?:s|min)/ })).toBeVisible(LONG);
      await expect(messages(page).getByText('Video call started')).toHaveCount(0);
    }
    captions.endStep('The history: one card per call with its start time and length.');
  } finally {
    await Promise.all(contexts.map((c) => c.close()));
    await browser.close();
  }
});

test('a voice call becomes video both ways mid-call; the answering side hangs up and both screens close', async ({ browser: _browser }) => {
  // Owner, 12 Dec 2026: the other person never saw the caller's video, turning the camera on
  // during a call crashed the answering app, and the screen stayed after the other side hung up.
  test.setTimeout(240_000);
  const browser = await chromium.launch({ args: ['--use-fake-ui-for-media-stream', '--use-fake-device-for-media-stream'] });
  const alice = account('midva');
  const bob = account('midvb');
  const contexts = await Promise.all([context(browser), context(browser)]);
  try {
    const [caller, callee] = await Promise.all(contexts.map((c) => c.newPage()));
    await signUp(caller, alice);
    await signUp(callee, bob);
    for (const a of [alice, bob]) {
      await entitle(a);
    }
    await connectRemotely(caller, callee, alice, bob);
    await startChat(caller, bob.username);
    await openChat(callee, alice.username);

    await caller.getByRole('button', { name: `Call ${bob.username}` }).click();
    await callee.getByRole('button', { name: `Accept call from ${alice.username}` }).click(LONG);
    for (const page of [caller, callee]) await expect(callScreen(page).getByRole('status')).toHaveText(/^0:\d\d$/, LONG);
    // The answering side turns its camera on first, then the caller: each sees the other's picture.
    for (const [page, other, them] of [[callee, caller, bob], [caller, callee, alice]] as const) {
      await callScreen(page).getByRole('button', { name: 'Turn camera on' }).click();
      await expect(callScreen(page).getByLabel('Your camera')).toBeVisible(LONG);
      const remote = callScreen(other).getByLabel(`${them.username}’s camera`);
      await expect(remote).toBeVisible(LONG);
      await expect.poll(() => remote.evaluate((v: HTMLVideoElement) => v.videoWidth), LONG).toBeGreaterThan(0);
    }
    // Bob hangs up: Alice's screen closes at once, like Bob's (owner, 16 Dec 2026).
    await callScreen(callee).getByRole('button', { name: 'End call' }).click();
    for (const page of [callee, caller]) await closed(page);
  } finally {
    await Promise.all(contexts.map((c) => c.close()));
    await browser.close();
  }
});

test('a relay this device cannot reach: both sides get a plain network reason, not "cancelled"', async ({ browser }, info) => {
  // Marco, 12 Dec 2026: staging dropped UDP to the relay, the call sat on "Connecting…" and was
  // hung up as "cancelled". Alice's browser now gets a relay address nothing answers on (the API's
  // answer is rewritten); Bob's relay works. Alice's side says it can't reach the call server, Bob's
  // that it can't reach her device, both without technical detail, and the history says "failed".
  test.setTimeout(240_000);
  const captions = proofCaptions(info);
  const alice = account('netca');
  const bob = account('netcb');
  const contexts = await Promise.all([context(browser), context(browser)]);
  try {
    const [caller, callee] = await Promise.all(contexts.map((c) => c.newPage()));
    await signUp(caller, alice);
    await signUp(callee, bob);
    for (const a of [alice, bob]) {
      await entitle(a);
    }
    await connectRemotely(caller, callee, alice, bob);
    await startChat(caller, bob.username);
    // Alice's relay: a closed local port (like a firewall that drops the relay's UDP and TCP).
    await contexts[0].route(/\/calls(\/[^/]+\/turn)?$/, async (route) => {
      const response = await route.fetch();
      const body = await response.json().catch(() => null);
      if (!body?.ice_servers) return route.fulfill({ response });
      body.ice_servers = (body.ice_servers as { urls: string | string[]; username?: string; credential?: string }[]).map((s) => ({
        ...s, urls: (Array.isArray(s.urls) ? s.urls : [s.urls]).map((u) => u.replace(/^(turns?|stun):[^?]+/, '$1:127.0.0.1:9')),
      }));
      return route.fulfill({ response, json: body });
    });
    await openChat(callee, alice.username);
    await caller.getByRole('button', { name: `Call ${bob.username}` }).click();
    await expect(incoming(callee)).toBeVisible(LONG);
    await callee.getByRole('button', { name: `Accept call from ${alice.username}` }).click();
    captions.endStep('Alice calls Bob; her device cannot reach the call relay.');

    await expect(callScreen(caller).getByRole('status')).toHaveText(/^Couldn’t reach the call server: network\./, LONG);
    await expect(callScreen(callee).getByRole('status')).toHaveText(/^Couldn’t reach the other person’s device: network\./, LONG);
    for (const page of [caller, callee]) {
      await expect(callScreen(page)).not.toContainText(/\b(ICE|TURN|STUN|SDP)\b|[Cc]andidate|\b\d+\.\d+\.\d+\.\d+\b|[Ee]rror code/);
      await expect(callScreen(page).getByRole('button', { name: 'Close' })).toBeVisible();
    }
    captions.endStep('Both screens say why in plain words and stay until closed.');
    await callScreen(caller).getByRole('button', { name: 'Close' }).click();
    await expect(messages(caller).locator('[data-system="call"]').last()).toContainText(/failed/i, LONG);
  } finally {
    await Promise.all(contexts.map((c) => c.close()));
  }
});
