import { expect, test, type Page } from '@playwright/test';

// Marco, 15 Dec 2026: a voice message (and the run of voice messages after it) keeps playing while
// you move around the app: other tabs, other chats, profiles, settings. The audio lives at app
// level, not in the chat bubble, and a mini-player above the tab bar shows it outside its chat
// (picture, name, play/pause, stop, progress; a tap goes back to the message).
// Apple: AppVoicePlayerUITests (written, run through the Apple queue).

test.use({ viewport: { width: 390, height: 844 } });

async function fakeMicrophone(page: Page) {
  await page.addInitScript(() => {
    navigator.mediaDevices.getUserMedia = async () => {
      const ctx = new AudioContext();
      const osc = ctx.createOscillator();
      const dest = ctx.createMediaStreamDestination();
      osc.connect(dest);
      osc.start();
      return dest.stream;
    };
  });
}
const log = (page: Page) => page.getByRole('log', { name: 'Messages' });
const tabBar = (page: Page) => page.getByRole('navigation', { name: 'Main navigation' });
const mini = (page: Page) => page.getByRole('group', { name: /^Playing / });
// The app's one audio element, at the app root (not inside any screen).
const player = (page: Page) => page.locator('audio[data-voice-player]').evaluate((audio: HTMLAudioElement) =>
  ({ paused: audio.paused, src: audio.src, time: audio.currentTime, atRoot: audio.parentElement === document.body }));

async function sendVoice(page: Page, ms: number) {
  const box = (await page.getByRole('button', { name: 'Record a voice message' }).boundingBox())!;
  await page.mouse.move(box.x + box.width / 2, box.y + box.height / 2);
  await page.mouse.down();
  await expect(page.getByRole('timer', { name: 'Recording time' })).toBeVisible();
  await page.waitForTimeout(ms);
  await page.mouse.up();
}
async function openChristopher(page: Page) {
  await page.goto('/#chats');
  await page.getByRole('button', { name: /^Open conversation with Christopher/ }).first().click();
  await log(page).waitFor();
}

test.beforeEach(async ({ page }) => fakeMicrophone(page));

test('a voice message keeps playing on the Posts tab, with the mini-player above the tab bar', async ({ page }) => {
  await openChristopher(page);
  const before = await log(page).locator('.cf-voice').count();
  await sendVoice(page, 4000);
  await expect(log(page).locator('.cf-voice')).toHaveCount(before + 1, { timeout: 10_000 });
  const voice = log(page).locator('.cf-voice').nth(before);
  await voice.getByRole('button', { name: 'Play voice message' }).click();
  await expect(voice.getByRole('button', { name: 'Pause voice message' })).toBeVisible();
  // Inside its chat there is no mini-player.
  await expect(mini(page)).toHaveCount(0);

  await tabBar(page).getByRole('link', { name: 'Posts', exact: true }).click();
  await expect(log(page)).toHaveCount(0);
  // Still playing: the app's own audio element, not one inside the (closed) chat.
  await expect.poll(async () => (await player(page))?.paused).toBe(false);
  expect((await player(page))?.atRoot).toBe(true);
  const start = (await player(page))!.time;
  await expect.poll(async () => (await player(page))!.time).toBeGreaterThan(start + 0.4);

  // The mini-player: above the tab bar, with the sender, pause/play, stop and progress.
  await expect(mini(page)).toBeVisible();
  const bar = (await mini(page).boundingBox())!;
  const nav = (await tabBar(page).boundingBox())!;
  expect(bar.y + bar.height).toBeLessThanOrEqual(nav.y);
  await expect(mini(page).getByRole('progressbar', { name: 'Playback position' })).toBeVisible();
  await mini(page).getByRole('button', { name: 'Pause', exact: true }).click();
  await expect.poll(async () => (await player(page))?.paused).toBe(true);
  await expect(mini(page)).toBeVisible();
  await mini(page).getByRole('button', { name: 'Play', exact: true }).click();
  await expect.poll(async () => (await player(page))?.paused).toBe(false);

  // Other tabs too (People, Events): it keeps playing.
  await tabBar(page).getByRole('link', { name: 'People', exact: true }).click();
  await expect.poll(async () => (await player(page))?.paused).toBe(false);
  await expect(mini(page)).toBeVisible();

  // A tap goes back to the chat at the message; the mini-player hides there, playback goes on.
  await mini(page).getByRole('button', { name: /^Back to the message from / }).click();
  await log(page).waitFor();
  await expect(mini(page)).toHaveCount(0);
  await expect(log(page).locator('.cf-voice').nth(before).getByRole('button', { name: 'Pause voice message' })).toBeVisible();
});

test('stop in the mini-player ends playback', async ({ page }) => {
  await openChristopher(page);
  const before = await log(page).locator('.cf-voice').count();
  await sendVoice(page, 4000);
  await expect(log(page).locator('.cf-voice')).toHaveCount(before + 1, { timeout: 10_000 });
  await log(page).locator('.cf-voice').nth(before).getByRole('button', { name: 'Play voice message' }).click();
  await tabBar(page).getByRole('link', { name: 'Posts', exact: true }).click();
  await expect(mini(page)).toBeVisible();
  await mini(page).getByRole('button', { name: 'Stop playback' }).click();
  await expect(mini(page)).toHaveCount(0);
  await expect.poll(async () => (await player(page))?.paused).toBe(true);
});

test('the run of voice messages goes on to the next one while you are on another tab', async ({ page }) => {
  await openChristopher(page);
  const before = await log(page).locator('.cf-voice').count();
  await sendVoice(page, 1500);
  await expect(log(page).locator('.cf-voice')).toHaveCount(before + 1, { timeout: 10_000 });
  await sendVoice(page, 1500);
  await expect(log(page).locator('.cf-voice')).toHaveCount(before + 2, { timeout: 10_000 });
  await log(page).locator('.cf-voice').nth(before).getByRole('button', { name: 'Play voice message' }).click();
  await expect.poll(async () => (await player(page))?.paused).toBe(false);
  const first = (await player(page))!.src;

  await tabBar(page).getByRole('link', { name: 'Posts', exact: true }).click();
  // The first ends and the second starts by itself, with the chat closed.
  await expect.poll(async () => (await player(page))!.src, { timeout: 8_000 }).not.toBe(first);
  await expect.poll(async () => (await player(page))?.paused).toBe(false);
  // The last one ends: nothing plays and the mini-player goes away.
  await expect(mini(page)).toHaveCount(0, { timeout: 8_000 });
});
