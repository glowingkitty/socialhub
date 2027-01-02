import { expect, test, type Page } from '@playwright/test';

// Marco, 30 Nov 2026 (docs/specs/chat-files.md "Recording while you move around"): a voice
// recording started in a chat keeps running while you switch tabs and open other chats; a pill
// at the top of every screen shows it ("● 0:42 · Anna") and takes you back; one recording at a
// time (another recording or a call asks to finish first); a page closed mid-recording leaves
// the recorded part as a draft in that chat.

async function fakeMicrophone(page: Page) {
  await page.addInitScript(() => {
    navigator.mediaDevices.getUserMedia = async () => {
      const ctx = new AudioContext();
      const osc = ctx.createOscillator();
      const gain = ctx.createGain();
      osc.frequency.value = 220; gain.gain.value = 0.5;
      const dest = ctx.createMediaStreamDestination();
      osc.connect(gain).connect(dest);
      osc.start();
      return dest.stream;
    };
  });
}
const log = (page: Page) => page.getByRole('log', { name: 'Messages' });
const tabBar = (page: Page) => page.getByRole('navigation', { name: 'Main navigation' });
const pill = (page: Page) => page.getByRole('group', { name: /^Recording a voice message for / });
const seconds = (clock: string | null) => { const [m, s] = (clock ?? '0:0').split(':').map(Number); return m * 60 + s; };
const pillTime = (page: Page) => pill(page).getByRole('timer', { name: 'Recording time' }).textContent().then(seconds);

async function openChat(page: Page, chat: RegExp) {
  await tabBar(page).getByRole('link', { name: 'Chats', exact: true }).click();
  await page.getByRole('button', { name: chat }).first().click();
  // Wait for this chat (the one closing may still be on screen for a moment).
  const name = chat.source.match(/with (\w+)/)![1];
  await expect(log(page)).toHaveCount(1);
  // Only that chat's header (the closing chat's panel goes away).
  await expect(page.locator('.chat-header .partner strong')).toHaveText([new RegExp(name)]);
}
/** Hands-free recording, as keyboards and screen readers start it. */
async function handsFree(page: Page) {
  await page.getByRole('button', { name: 'Record a voice message' }).focus();
  await page.keyboard.press('Enter');
}
async function startRecording(page: Page) {
  await handsFree(page);
  await expect(page.getByRole('timer', { name: 'Recording time' })).toBeVisible();
}

/** The pill covers no other control (buttons and links) on the screen, once it has settled. */
async function coversNothing(page: Page) {
  await expect.poll(() => overlapping(page), { timeout: 5_000 }).toEqual([]);
}
function overlapping(page: Page) {
  return page.evaluate(() => {
    const own = document.querySelector('.voice-pill')!;
    const box = own.getBoundingClientRect();
    return [...document.querySelectorAll('button, a[href], input, textarea, [role="button"]')]
      .filter((el) => !own.contains(el) && (el as HTMLElement).offsetParent !== null)
      .filter((el) => {
        const r = el.getBoundingClientRect();
        if (!r.width || !r.height || getComputedStyle(el).visibility === 'hidden') return false;
        const hit = document.elementFromPoint(r.left + r.width / 2, r.top + r.height / 2);
        if (!hit || !el.contains(hit) && !hit.contains(el) && !own.contains(hit)) return false;
        return r.left < box.right && r.right > box.left && r.top < box.bottom && r.bottom > box.top;
      })
      .map((el) => el.getAttribute('aria-label') || el.textContent?.trim().slice(0, 30));
  });
}

test.beforeEach(async ({ page }) => {
  await fakeMicrophone(page);
  await page.goto('/#chats');
});

test('recording keeps running across tabs and chats; the pill returns to it; stop sends the whole recording', async ({ page }) => {
  await openChat(page, /^Open conversation with Christopher/);
  await startRecording(page);
  // In its own chat the composer shows the controls: no pill.
  await expect(pill(page)).toHaveCount(0);
  // Another chat (on wide screens it stays open beside the tabs below).
  await openChat(page, /^Open conversation with Friday Makers, group/);
  await expect(pill(page)).toBeVisible();
  await coversNothing(page);

  await tabBar(page).getByRole('link', { name: 'Events', exact: true }).click();
  await expect(pill(page)).toBeVisible();
  await expect(pill(page)).toContainText('Christopher');
  await coversNothing(page);
  const first = await pillTime(page);

  await tabBar(page).getByRole('link', { name: 'People', exact: true }).click();
  await expect(pill(page)).toBeVisible();
  await coversNothing(page);
  await expect.poll(() => pillTime(page), { timeout: 5_000 }).toBeGreaterThan(first);

  // Scrolling (the bars hide on People) leaves the pill in place.
  await page.mouse.wheel(0, 600);
  await expect(pill(page)).toBeInViewport();

  // Another chat: the pill stays; a second recording asks to finish this one first.
  await openChat(page, /^Open conversation with Friday Makers, group/);
  await expect(pill(page)).toBeVisible();
  await page.getByRole('button', { name: 'Record a voice message' }).click();
  const ask = page.getByRole('alertdialog', { name: 'Finish your voice message first' });
  await expect(ask).toContainText('recording another one');
  await ask.getByRole('button', { name: 'Go to recording' }).click();

  // Back in Christopher's chat, still recording.
  await expect(page.getByRole('button', { name: 'Call Christopher' })).toBeVisible();
  const timer = page.getByRole('timer', { name: 'Recording time' });
  await expect(timer).toBeVisible();
  await expect(pill(page)).toHaveCount(0);
  await expect.poll(async () => seconds(await timer.textContent()), { timeout: 6_000 }).toBeGreaterThanOrEqual(4);
  const recorded = seconds(await timer.textContent());

  // Pause and resume from the composer.
  await page.getByRole('button', { name: 'Pause recording' }).click();
  await expect(page.getByText('Paused', { exact: true })).toBeVisible();
  await page.getByRole('button', { name: 'Resume recording' }).click();

  await page.getByRole('button', { name: 'Send', exact: true }).click();
  // The whole recording went out: its length covers the time spent on the other screens.
  const slider = log(page).locator('.cf-voice').last().getByRole('slider', { name: 'Voice message position' });
  // (The message carries the decoded audio's length; a starved CPU can make the fake microphone
  // deliver up to a second less audio than the wall clock shows.)
  await expect.poll(() => slider.getAttribute('aria-valuemax').then(Number)).toBeGreaterThanOrEqual(recorded - 1);
});

test('cancel and stop from the pill without going back', async ({ page }) => {
  await openChat(page, /^Open conversation with Christopher/);
  await startRecording(page);
  await openChat(page, /^Open conversation with Friday Makers, group/);
  await tabBar(page).getByRole('link', { name: 'Events', exact: true }).click();
  await pill(page).getByRole('button', { name: 'Cancel recording' }).click();
  await expect(pill(page)).toHaveCount(0);
  await openChat(page, /^Open conversation with Christopher/);
  await expect(page.getByRole('textbox', { name: 'Message', exact: true })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Play recording' })).toHaveCount(0);

  await startRecording(page);
  await openChat(page, /^Open conversation with Friday Makers, group/);
  await tabBar(page).getByRole('link', { name: 'People', exact: true }).click();
  await page.waitForTimeout(1200);
  await pill(page).getByRole('button', { name: 'Stop recording' }).click();
  await expect(pill(page)).toHaveCount(0);
  await expect(page.getByText(/voice message for Christopher.* is ready to send/)).toBeVisible();
  // The chat holds the stopped recording, ready to send.
  await openChat(page, /^Open conversation with Christopher/);
  await expect(page.getByRole('button', { name: 'Play recording' })).toBeVisible();
});

test('tapping the pill returns to the right chat; a call pauses the recording instead of waiting for it', async ({ page }) => {
  await openChat(page, /^Open conversation with Christopher/);
  await startRecording(page);
  await openChat(page, /^Open conversation with Friday Makers, group/);
  await tabBar(page).getByRole('link', { name: 'Events', exact: true }).click();
  await expect(pill(page)).toBeVisible();
  await pill(page).getByRole('button', { name: /^Back to the recording for Christopher/ }).click();
  await expect(page.getByRole('timer', { name: 'Recording time' })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Pause recording' })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Cancel recording' })).toBeVisible();

  // Owner, 13 Dec 2026: starting a call never waits for the recording; it pauses, keeping the draft.
  await page.getByRole('button', { name: /^Call Christopher/ }).click();
  await expect(page.getByRole('alertdialog', { name: 'Finish your voice message first' })).toHaveCount(0);
  const call = page.getByRole('dialog', { name: /^Call with Christopher/ });
  await expect(call).toBeVisible();
  await call.getByRole('button', { name: 'End call' }).click();
  await expect(call).toHaveCount(0, { timeout: 5000 });
  // After the call: the paused draft with Resume, Send and Cancel.
  await expect(page.getByRole('button', { name: 'Resume recording' })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Send', exact: true })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Cancel recording' })).toBeVisible();
  const before = seconds(await page.getByRole('timer', { name: 'Recording time' }).textContent());
  await page.waitForTimeout(1500);
  expect(seconds(await page.getByRole('timer', { name: 'Recording time' }).textContent())).toBe(before);
  // Resume works, then cancel.
  await page.getByRole('button', { name: 'Resume recording' }).click();
  await expect(page.getByRole('button', { name: 'Pause recording' })).toBeVisible();
  await page.getByRole('button', { name: 'Cancel recording' }).click();
});

test('a call ringing in mid-recording pauses it; answering and declining both work, the draft stays', async ({ page }) => {
  await openChat(page, /^Open conversation with Christopher/);
  await startRecording(page);
  await page.waitForTimeout(1200);
  // Ringing in: the recording pauses at once.
  await expect.poll(() => page.evaluate(() => typeof window.__socialhubIncomingCall)).toBe('function');
  await page.evaluate(() => window.__socialhubIncomingCall?.('Lena'));
  // The incoming sheet (an alert dialog with Accept and Decline), never "Finish your voice message first".
  const sheet = page.getByRole('alertdialog').filter({ has: page.getByRole('button', { name: 'Accept call from Lena' }) });
  const callScreen = page.getByRole('dialog', { name: /^Call with Lena/ });
  await expect(sheet).toBeVisible();
  await expect(page.getByRole('alertdialog', { name: 'Finish your voice message first' })).toHaveCount(0);
  // Decline: the paused recording stays.
  await sheet.getByRole('button', { name: 'Decline call from Lena' }).click();
  await expect(sheet).toHaveCount(0);
  const close = callScreen.getByRole('button', { name: 'Close', exact: true });
  if (await close.isVisible().catch(() => false)) await close.click();
  await expect(callScreen).toHaveCount(0, { timeout: 5000 });
  await expect(page.getByRole('button', { name: 'Resume recording' })).toBeVisible();
  // Another call rings in and is answered: it starts normally; afterwards the draft is still paused.
  await page.evaluate(() => window.__socialhubIncomingCall?.('Lena'));
  await expect(sheet).toBeVisible();
  await sheet.getByRole('button', { name: 'Accept call from Lena' }).click();
  await expect(callScreen.getByRole('button', { name: 'End call' })).toBeVisible();
  await expect(page.getByRole('alertdialog', { name: 'Finish your voice message first' })).toHaveCount(0);
  await callScreen.getByRole('button', { name: 'End call' }).click();
  await expect(callScreen).toHaveCount(0, { timeout: 5000 });
  await openChat(page, /^Open conversation with Christopher/);
  await expect(page.getByRole('button', { name: 'Resume recording' })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Send', exact: true })).toBeVisible();
  await page.getByRole('button', { name: 'Cancel recording' }).click();
});

test('a reload mid-recording keeps the recorded part as a draft in that chat', async ({ page }) => {
  await openChat(page, /^Open conversation with Christopher/);
  await startRecording(page);
  await page.waitForTimeout(2500);
  // Kept sealed (lib/secure-store.ts): no clear-text drafts database, one sealed row whose chat
  // title and audio type are not readable.
  const stored = await page.evaluate(async () => {
    const names = (await indexedDB.databases()).map((d) => d.name);
    const rows = await new Promise<unknown[]>((resolve) => {
      const open = indexedDB.open('socialhub-voice-drafts-v2');
      open.onsuccess = () => {
        const db = open.result;
        if (!db.objectStoreNames.contains('items')) { db.close(); resolve([]); return; }
        const all = db.transaction('items').objectStore('items').getAll();
        all.onsuccess = () => { db.close(); resolve(all.result); };
      };
      open.onerror = () => resolve([]);
    });
    return { legacy: names.includes('socialhub-voice-drafts'), rows: rows.length, clear: JSON.stringify(rows).includes('Christopher') };
  });
  expect(stored).toEqual({ legacy: false, rows: 1, clear: false });
  await page.reload();
  await expect(pill(page)).toHaveCount(0);
  await openChat(page, /^Open conversation with Christopher/);
  await expect(page.getByRole('button', { name: 'Play recording' })).toBeVisible({ timeout: 10_000 });
  await expect(page.getByRole('status').filter({ hasText: 'Recovered' })).toBeVisible();
  await page.getByRole('button', { name: 'Send', exact: true }).click();
  const slider = log(page).locator('.cf-voice').last().getByRole('slider', { name: 'Voice message position' });
  await expect.poll(() => slider.getAttribute('aria-valuemax').then(Number)).toBeGreaterThanOrEqual(1);
  // The field comes back once the draft is deleted from this browser.
  await expect(page.getByRole('textbox', { name: 'Message', exact: true })).toBeVisible();
  // Sent: the draft is gone after another reload.
  await page.reload();
  await openChat(page, /^Open conversation with Christopher/);
  await expect(page.getByRole('textbox', { name: 'Message', exact: true })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Play recording' })).toHaveCount(0);
});
