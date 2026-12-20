// Records the add-contact flow (real Playwright video + WebVTT captions) at phone 390×844
// and laptop 1440×900. Camera: Chromium fake device alternating an Instagram and a Telegram
// QR code. Location: fixed position in Berlin. Places, city lookup and map tiles use the real
// public OSM services (Overpass, Photon, tile.openstreetmap.org) — a handful of requests.
// Needs a running local app (pnpm dev) and Playwright's full Chromium build.
// Output stays local in test-results/add-contact-proof/.
import { chromium, expect } from '@playwright/test';
import { createHash } from 'node:crypto';
import { spawnSync } from 'node:child_process';
import { mkdir, readFile, rm, writeFile } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { fakeCameraArgs, fakeCameraFile } from './fake-camera.mjs';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const output = path.join(root, 'test-results/add-contact-proof');
const baseURL = process.env.PROOF_BASE_URL || 'http://127.0.0.1:5187';
const devices = { phone: { width: 390, height: 844 }, laptop: { width: 1440, height: 900 } };
const INSTAGRAM_QR = 'https://www.instagram.com/robin.sketches.demo?igsh=ZXhhbXBsZTEyMw==&utm_source=qr';
const TELEGRAM_QR = 'https://t.me/robin_demo';
const HERE = { latitude: 52.5132, longitude: 13.4537, accuracy: 20 };
const hash = (data) => createHash('sha256').update(data).digest('hex');
const time = (seconds) => {
  const ms = Math.max(0, Math.round(seconds * 1000));
  return `${String(Math.floor(ms / 3600000)).padStart(2, '0')}:${String(Math.floor(ms / 60000) % 60).padStart(2, '0')}:${String(Math.floor(ms / 1000) % 60).padStart(2, '0')}.${String(ms % 1000).padStart(3, '0')}`;
};
function media(command, args) {
  const result = spawnSync(command, args, { timeout: 60000, encoding: 'utf8' });
  if (result.status !== 0) throw Error(`${command} failed: ${result.stderr?.slice(-1200)}`);
  return result.stdout;
}

try { await fetch(baseURL + '/'); } catch { throw Error('Start the local app with pnpm --dir frontend dev first.'); }
await rm(output, { recursive: true, force: true });
await mkdir(output, { recursive: true });
const photo = await readFile(path.join(root, 'static/images/alex.jpg'));
const browser = await chromium.launch({ channel: 'chromium', args: fakeCameraArgs(fakeCameraFile('proof-instagram-telegram', INSTAGRAM_QR, TELEGRAM_QR)) });
const manifest = {
  createdAt: new Date().toISOString(), baseURL, scriptSha256: hash(await readFile(fileURLToPath(import.meta.url))),
  camera: 'Chromium fake capture device alternating an Instagram and a Telegram profile QR code',
  location: 'Fixed geolocation (xHain, Berlin); real Overpass/Photon/OSM tile responses',
  photo: 'static/images/alex.jpg (illustrative fixture image)', visualReview: 'pending', clips: [],
};

for (const [device, viewport] of Object.entries(devices)) {
  const id = `add-contact-${device}`;
  const sourceDir = path.join(output, 'source', id);
  await mkdir(sourceDir, { recursive: true });
  const context = await browser.newContext({
    viewport, timezoneId: 'Europe/Berlin', reducedMotion: 'no-preference', recordVideo: { dir: sourceDir, size: viewport },
    permissions: ['camera', 'geolocation'], geolocation: HERE,
  });
  const page = await context.newPage();
  const errors = [];
  page.on('pageerror', (error) => errors.push(error.message));
  const start = Date.now();
  const cues = [];
  const caption = async (text, hold = 1400) => { cues.push({ start: (Date.now() - start) / 1000, text }); await page.waitForTimeout(hold); };

  await page.goto(baseURL + '/?palette=terracotta#people');
  await expect(page.locator('[data-circle]').first()).toBeVisible();
  await page.evaluate(() => document.fonts.ready);
  await page.waitForTimeout(600);
  const ready = (Date.now() - start) / 1000;
  await caption('People: tap + to add someone you just met.', 1200);
  await page.getByRole('button', { name: 'Add contact', exact: true }).click();
  await caption('The scan screen slides in from the right; the camera starts once it is in place.', 300);
  const form = page.getByRole('region', { name: 'Enter a contact' });
  const linked = form.getByRole('button', { name: /(Instagram|Telegram) linked:/ });
  await expect(linked).toHaveCount(1, { timeout: 15000 });
  const first = (await linked.getAttribute('aria-label')).startsWith('Instagram') ? 'Instagram' : 'Telegram';
  const second = first === 'Instagram' ? 'Telegram' : 'Instagram';
  await expect(form.getByLabel('Name', { exact: true })).toBeFocused();
  await caption(`The camera reads ${first === "Instagram" ? "an" : "a"} ${first} QR code; the form opens with it linked.`);
  await form.getByLabel('Name', { exact: true }).pressSequentially('Robin Lee', { delay: 45 });
  await form.getByRole('button', { name: `Add ${second}` }).click();
  await expect(page.getByText(`Scan the ${second} QR code`)).toBeVisible();
  await caption(`Faded icons add more apps: the scanner now asks for ${second}.`, 300);
  await expect(form.getByRole('button', { name: `${second} linked:`, exact: false })).toBeVisible({ timeout: 15000 });
  await expect(form.getByLabel('Name', { exact: true })).toHaveValue('Robin Lee');
  await caption('Both accounts are linked; the name is kept.');
  await form.getByLabel('Take or choose a photo of you two').setInputFiles({ name: 'us.jpg', mimeType: 'image/jpeg', buffer: photo });
  await expect(form.getByRole('img', { name: 'Contact photo' })).toBeVisible();
  await caption('Add a photo of you two (camera or library).', 1100);
  await form.getByRole('textbox', { name: 'Where did you meet?' }).click();
  await expect(form.getByRole('radiogroup', { name: 'Nearby places' }).getByRole('radio', { checked: true })).toBeVisible({ timeout: 20000 });
  await expect(form.getByRole('list', { name: 'Home cities' })).toContainText('Berlin, Germany');
  await form.getByRole('radiogroup', { name: 'Nearby places' }).scrollIntoViewIfNeeded();
  await caption('Tapping “Where did you meet?” asks for location; the closest place is preselected.', 2000);
  await form.getByRole('list', { name: 'Home cities' }).scrollIntoViewIfNeeded();
  await caption('Home city is prefilled as a removable chip.', 1200);
  await form.getByRole('button', { name: 'Save contact' }).click();
  const pane = page.getByRole('region', { name: 'Contact details' });
  await expect(pane.getByRole('heading', { name: 'Robin Lee' })).toBeVisible();
  await expect(pane.getByRole('img', { name: 'Photo of Robin Lee' })).toBeVisible();
  await page.waitForTimeout(700);
  await caption('Save crossfades into the saved profile.', 1800);
  await pane.getByRole('heading', { name: 'We met here' }).scrollIntoViewIfNeeded();
  await caption('“We met here” shows the place on an OpenStreetMap map.', 1500);
  await pane.getByRole('button', { name: 'People', exact: true }).click();
  await expect(page.locator('[data-circle="current:berlin"] [data-person-id]').first()).toHaveAttribute('data-person-id', /^contact:/);
  await page.locator('[data-circle="current:berlin"]').scrollIntoViewIfNeeded();
  await caption('The contact appears first in the Berlin grid.', 1500);
  await page.locator('[data-circle="current:berlin"]').getByRole('button', { name: "View Robin Lee's profile" }).click();
  await expect(page.getByRole('region', { name: 'Contact details' }).getByRole('heading', { name: 'Robin Lee' })).toBeVisible();
  await caption('Profiles slide in from the right.', 1200);
  await page.getByRole('region', { name: 'Contact details' }).getByRole('button', { name: 'People', exact: true }).click();
  await expect(page.getByRole('region', { name: 'Contact details' })).toHaveCount(0);
  await caption('Back slides the profile out to the right.', 1000);
  const stored = await page.evaluate(() => JSON.parse(globalThis.__shStored('socialhub-ui-demo-v1')).contacts[0]);
  expect(stored.accounts.map((account) => account.raw).sort()).toEqual([INSTAGRAM_QR, TELEGRAM_QR].sort());
  expect(errors).toEqual([]);
  await page.waitForTimeout(400);

  const video = page.video();
  await context.close();
  const source = await video.path();
  const destination = path.join(output, `${id}.mp4`);
  const trim = Math.max(0, ready - 0.25);
  media('ffmpeg', ['-y', '-loglevel', 'error', '-ss', String(trim), '-i', source, '-an', '-c:v', 'libx264', '-preset', 'fast', '-crf', '23', '-pix_fmt', 'yuv420p', '-movflags', '+faststart', destination]);
  const duration = Number(media('ffprobe', ['-v', 'error', '-show_entries', 'format=duration', '-of', 'default=noprint_wrappers=1:nokey=1', destination]).trim());
  if (duration > 50) throw Error(`${id} is ${duration.toFixed(1)}s; keep it short.`);
  const adjusted = cues.map((cue, index) => ({ start: Math.max(0, cue.start - trim), end: Math.min(duration, index + 1 < cues.length ? cues[index + 1].start - trim : duration), text: cue.text }));
  for (const cue of adjusted) if (cue.end <= cue.start) throw Error('Invalid caption timing');
  const vtt = 'WEBVTT\n\n' + adjusted.map((cue, index) => `${index + 1}\n${time(cue.start)} --> ${time(cue.end)}\n${cue.text}\n`).join('\n');
  await writeFile(path.join(output, `${id}.vtt`), vtt);
  const frameDir = path.join(output, 'frames', id);
  await mkdir(frameDir, { recursive: true });
  const stamps = [...new Set([0, ...adjusted.map((cue) => Math.min(duration - 0.05, cue.start + 0.3)), Math.max(0, duration - 0.25)].map((value) => Number(value.toFixed(2))))].sort((a, b) => a - b).slice(0, 12);
  const frames = stamps.map((timestamp, index) => {
    const file = path.join(frameDir, `frame-${String(index).padStart(2, '0')}.png`);
    media('ffmpeg', ['-y', '-loglevel', 'error', '-ss', String(timestamp), '-i', destination, '-frames:v', '1', file]);
    return { timestamp, path: path.relative(output, file) };
  });
  manifest.clips.push({ id, device, viewport, duration, video: `${id}.mp4`, captions: `${id}.vtt`, videoSha256: hash(await readFile(destination)), captionSha256: hash(vtt), sourceVideo: path.relative(output, source), frames, assertions: 'passed', visualReview: 'pending' });
  console.log(`Saved ${id}: ${duration.toFixed(1)}s, ${frames.length} review frames`);
}
await browser.close();
await writeFile(path.join(output, 'manifest.json'), JSON.stringify(manifest, null, 2) + '\n');
