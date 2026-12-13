/**
 * Group calls against the real server, the WASM core and a real TURN relay (docs/specs/calls.md
 * "Group calls"): three browsers in one peer-to-peer mesh, the server only signals.
 *
 * - Any member may call and join (no "met in person" check); members who haven't met are relayed,
 *   so every connection in this mesh is TURN-only.
 * - Each device holds one connection per other participant (a mesh of three is three connections).
 * - Every frame that arrives is end-to-end encrypted with its sender's key: frames tapped in the
 *   receiving worker open in the Rust reference (`socialhub-crypto call_frame_open`) with exactly
 *   the key of the participant they came from.
 * - Everyone sees the same security code; nothing readable about the call reaches the server.
 * - Leaving: the call goes on for the others; the last one out writes the history line.
 */
import { expect, test, type Browser, type Page, type Request } from '@playwright/test';
import { spawnSync } from 'node:child_process';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { API_URL } from '../../playwright.real.config';
import { proofCaptions } from './proof';
import { account, cliDevice, openAccount, signUp, type Account } from './backend';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../..');
const CRYPTO = path.join(root, 'target/debug/socialhub-crypto');
const LONG = { timeout: 45_000 };
const NAME = 'Bouldering Thursday';
const messages = (page: Page) => page.getByRole('log', { name: 'Messages' });
const screen = (page: Page) => page.getByRole('dialog', { name: `Group call in ${NAME}` });
const tiles = (page: Page) => screen(page).getByRole('list', { name: 'People in the call' }).getByRole('listitem');
const sheet = (page: Page) => page.getByRole('alertdialog', { name: NAME });
const MARKERS = ['v=0', 'a=fingerprint', 'candidate:', 'a=ice-ufrag', 'a=ice-pwd', 'IN IP4', 'typ relay', 'typ host'];

type Mesh = { id: string; me: string; seat: string; peers: { id: string; account: string; state: string; relayed: boolean | null }[] };
type Hook = {
  tap(count: number): void;
  taps: { participant: string; kind: string; frameType: string | null; frame: string }[];
  group(): Mesh | null;
  groupStats(peer: string): Promise<Record<string, unknown>[]>;
  groupKeys(): Promise<{ me: string; media: Record<string, string> } | null>;
};
const hook = <T>(page: Page, run: (h: Hook) => T | Promise<T>) =>
  page.evaluate(`(${run.toString()})(window.__socialhubCalls)`) as Promise<T>;

async function context(browser: Browser) {
  return browser.newContext({ permissions: ['microphone', 'camera'] });
}
function record(pages: Page[]) {
  const seen: { url: string; body: string }[] = [];
  const keep = (req: Request) => {
    if (req.url().startsWith(API_URL) || req.url().includes('/api/')) seen.push({ url: req.url(), body: req.postData() ?? '' });
  };
  for (const p of pages) p.on('request', keep);
  return seen;
}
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
async function openGroup(page: Page) {
  await page.goto('/#chats');
  await page.getByRole('button', { name: new RegExp(`^Open conversation with ${NAME}, group`) }).first().click(LONG);
  await messages(page).waitFor();
}
function openFrame(material: string, frame: string, header = 1) {
  const r = spawnSync(CRYPTO, { input: JSON.stringify({ op: 'call_frame_open', material, header, frame }), encoding: 'utf8' });
  return r.status === 0 ? (JSON.parse(r.stdout) as { frame: string; key_index: number }) : null;
}

test('three browsers: a relayed mesh voice call, frames encrypted per sender, same code, leave, history', async ({ browser }, info) => {
  test.setTimeout(420_000);
  const captions = proofCaptions(info);
  const alice = account('gca');
  const bob = account('gcb');
  const carol = account('gcc');
  const contexts = await Promise.all([context(browser), context(browser), context(browser)]);
  await Promise.all(contexts.map((context) => context.addInitScript(() => {
    const getStats = RTCPeerConnection.prototype.getStats;
    const reported = new WeakSet<RTCPeerConnection>();
    RTCPeerConnection.prototype.getStats = async function (...args) {
      const firstConnectedReport = this.connectionState === 'connected' && !reported.has(this);
      if (firstConnectedReport) reported.add(this);
      const stats = await getStats.apply(this, args);
      if (!firstConnectedReport) return stats;
      // The first connected report can arrive before the browser exposes a selected ICE pair.
      const early = new Map<string, RTCStats>();
      stats.forEach((value, id) => {
        if (value.type !== 'candidate-pair') early.set(id, value);
      });
      return early as RTCStatsReport;
    };
  })));
  try {
    const [a, b, c] = await Promise.all(contexts.map((x) => x.newPage()));
    await signUp(a, alice);
    await signUp(b, bob);
    await signUp(c, carol);
    for (const who of [alice, bob, carol]) {
      const cli = cliDevice();
      await cli.login(who.email);
      cli.run(['development-entitlement']);
    }
    // Bob and Carol only know Alice remotely; nobody has met in person.
    await connect(a, b, alice, bob);
    await connect(a, c, alice, carol);
    await a.goto('/#chats');
    await a.getByRole('button', { name: 'Start a new chat' }).click();
    await a.getByRole('dialog', { name: 'Say hello to someone' }).getByRole('button', { name: /New group/ }).click();
    const dialog = a.getByRole('dialog', { name: 'New group' });
    await dialog.getByLabel('Group name').fill(NAME);
    await dialog.getByRole('button', { name: 'Next' }).click();
    const invite = a.getByRole('dialog', { name: 'Invite people' });
    for (const who of [bob.username, carol.username]) {
      await invite.getByRole('searchbox').fill(who);
      await invite.getByRole('checkbox', { name: new RegExp(who) }).click();
    }
    await invite.getByRole('button', { name: 'Create group' }).click();
    await expect(a.getByRole('link', { name: `Group info for ${NAME}` })).toBeVisible({ timeout: 60_000 });
    await openGroup(b);
    await openGroup(c);
    captions.endStep('Alice, Bob and Carol share a group; Bob and Carol have never met.');

    const wire = record([a, b, c]);
    await a.getByRole('button', { name: `Call ${NAME}` }).click();
    await expect(screen(a)).toBeVisible();
    await expect(screen(a).getByRole('status').first()).toHaveText(/Ringing the group…|Waiting for others…/, LONG);
    // Both members get the incoming sheet (any member may join).
    for (const p of [b, c]) {
      await expect(sheet(p)).toBeVisible(LONG);
      await expect(sheet(p)).toContainText(`${alice.username} is calling the group`);
    }
    await sheet(b).getByRole('button', { name: `Join the call in ${NAME}` }).click();
    await expect(tiles(a)).toHaveCount(2, LONG);
    await sheet(c).getByRole('button', { name: `Join the call in ${NAME}` }).click();
    for (const p of [a, b, c]) {
      await expect(tiles(p)).toHaveCount(3, LONG);
      await expect(screen(p).getByRole('status').first()).toHaveText(/^3 people · \d:\d\d$/, LONG);
    }
    captions.endStep('Alice calls the group; Bob and Carol join: three people, one mesh.');

    // The mesh: two connections per device, all connected and relayed (nobody has met).
    for (const [index, p] of [a, b, c].entries()) {
      await expect.poll(async () => {
        const mesh = await hook(p, (h) => h.group());
        return mesh?.peers.map(({ state, relayed }) => ({ state, relayed }));
      }, { ...LONG, message: `group-call mesh in browser ${index + 1}` }).toEqual([
        { state: 'connected', relayed: true },
        { state: 'connected', relayed: true },
      ]);
      const mesh = (await hook(p, (h) => h.group()))!;
      for (const peer of mesh.peers) {
        const stats = await p.evaluate(`window.__socialhubCalls.groupStats(${JSON.stringify(peer.id)})`) as Record<string, unknown>[];
        const local = stats.filter((s) => s.type === 'local-candidate').map((s) => String(s.candidateType));
        expect(new Set(local)).toEqual(new Set(['relay']));
      }
    }
    await expect(screen(a).getByText(/Relayed for people you haven’t met · your IP address is hidden from them/)).toBeVisible(LONG);

    // Everyone sees the same four.
    const codes: string[] = [];
    for (const p of [a, b, c]) {
      await screen(p).getByRole('button', { name: 'Call options' }).click(LONG);
      await screen(p).getByRole('menuitem', { name: 'Verify encryption' }).click();
      const code = screen(p).getByRole('group', { name: /^Security code:/ });
      await expect(code).toBeVisible(LONG);
      await expect(code).toContainText('Everyone in the call sees the same four.');
      codes.push((await code.getAttribute('aria-label'))!);
      await code.getByRole('button', { name: 'Done' }).click();
    }
    expect(new Set(codes).size).toBe(1);
    captions.endStep('All three see the same security code; every connection goes through the relay.');

    // Bob's worker saw frames from Alice and Carol; each opens with its sender's key only. The tap
    // starts now, with all three connected (before, Alice's frames alone would fill it).
    await hook(b, (h) => { h.taps.length = 0; h.tap(120); });
    await expect.poll(async () => new Set(await hook(b, (h) => h.taps.map((t) => t.participant))).size, LONG).toBe(2);
    const keys = (await hook(b, (h) => h.groupKeys()))!;
    const taps = await hook(b, (h) => h.taps);
    const senders = new Set<string>();
    for (const tap of taps) {
      expect(tap.participant).not.toBe(keys.me);
      senders.add(tap.participant);
      const opened = openFrame(keys.media[tap.participant], tap.frame);
      expect(opened, `opens with ${tap.participant}'s key`).not.toBeNull();
      for (const [other, material] of Object.entries(keys.media)) {
        if (other !== tap.participant) expect(openFrame(material, tap.frame), `not with ${other}'s key`).toBeNull();
      }
    }
    expect(senders.size).toBe(2);
    captions.endStep('Every frame Bob receives is encrypted with its sender’s own key.');

    // Carol leaves: Alice and Bob go on, with one connection each.
    await screen(c).getByRole('button', { name: 'Leave call' }).click();
    for (const p of [a, b]) await expect(tiles(p)).toHaveCount(2, LONG);
    await expect.poll(async () => (await hook(a, (h) => h.group()))?.peers.length, LONG).toBe(1);
    // Carol's chat offers to join again while the call runs.
    await openGroup(c);
    await expect(c.getByRole('button', { name: new RegExp(`^Join the voice call in ${NAME}, 2 people in it$`) })).toBeVisible(LONG);
    // Alice leaves, then Bob is the last one out: the history line with the length.
    await screen(a).getByRole('button', { name: 'Leave call' }).click();
    await expect(screen(b).getByRole('status').first()).toHaveText(/^Waiting for others/, LONG);
    await screen(b).getByRole('button', { name: 'Leave call' }).click();
    for (const p of [a, b, c]) {
      await openGroup(p);
      // One card per call (Marco, 13 Dec 2026): start time and length, no separate "started" line.
      const heads = messages(p).locator('[data-component="CallCard"] .call-card-head');
      await expect(heads.filter({ hasText: /^Group voice call · \d{1,2}:\d{2}(?:\s?[AP]M)? · \d+ (?:s|min)/ })).toBeVisible(LONG);
      await expect(messages(p).getByText('Group voice call started')).toHaveCount(0);
    }
    await expect(c.getByRole('button', { name: /^Join the voice call/ })).toHaveCount(0);
    captions.endStep('Carol and Alice leave; Bob is last out: every chat shows the group call and its length.');

    const calls = wire.filter((r) => r.url.includes('/calls'));
    expect(calls.some((r) => r.url.includes('/join'))).toBe(true);
    for (const r of wire) for (const m of MARKERS) expect(r.body, `${r.url} sent ${m}`).not.toContain(m);
  } finally {
    await Promise.all(contexts.map((x) => x.close()));
  }
});
