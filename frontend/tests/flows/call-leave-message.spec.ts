import { expect, test, type Page } from '@playwright/test';
import { camera, fakeCameraFile } from '../contact-helpers';

// Marco, 12 Dec 2026 (docs/specs/calls.md "Leave a message"), like FaceTime: an outgoing call
// nobody answers offers "Leave a voice message" (voice) or "Leave a video message" (video) after
// 5 seconds, at once when it was declined or busy; a group call only while nobody has joined.
// Tapping it ends the call and records in the chat: the voice recorder (pause, resume, cancel,
// send) or the camera recording a video message that goes to the media preview. The demo's
// people don't answer with `?callAnswer=never` (decline, busy). Apple: CallLeaveMessageUITests.

const fake = fakeCameraFile('call-leave-message', 'camera');
test.use({ ...camera(fake), permissions: ['camera', 'microphone'] });

const log = (page: Page) => page.getByRole('log', { name: 'Messages' });
const voiceButton = (page: Page) => page.getByRole('button', { name: 'Leave a voice message' });
const videoButton = (page: Page) => page.getByRole('button', { name: 'Leave a video message' });

async function openChat(page: Page, name: string, answer: string) {
  await page.goto(`/?callAnswer=${answer}#chats`);
  await page.getByRole('button', { name: new RegExp(`^Open conversation with ${name}(,|$)`) }).first().click();
  await log(page).waitFor();
}

test('an unanswered voice call offers a voice message after 5 seconds; it ends the call and records', async ({ page }) => {
  test.setTimeout(60_000);
  await openChat(page, 'Lena', 'never');
  await page.getByRole('button', { name: 'Call Lena' }).click();
  const screen = page.getByRole('dialog', { name: 'Call with Lena' });
  await expect(screen.getByRole('status')).toHaveText(/Calling…|Ringing…/);
  // Not before 5 seconds.
  await page.waitForTimeout(3000);
  await expect(voiceButton(page)).toHaveCount(0);
  await expect(voiceButton(page)).toBeVisible({ timeout: 4000 });
  await expect(videoButton(page)).toHaveCount(0);
  await voiceButton(page).click();
  // The call is gone and the chat records right away.
  await expect(screen).toHaveCount(0);
  await expect(page.getByRole('timer', { name: 'Recording time' })).toBeVisible({ timeout: 10_000 });
  await page.getByRole('button', { name: 'Pause recording' }).click();
  await expect(page.getByRole('button', { name: 'Resume recording' })).toBeVisible();
  await page.getByRole('button', { name: 'Resume recording' }).click();
  await expect(page.getByRole('button', { name: 'Pause recording' })).toBeVisible();
  // The attempt is in the history as a cancelled call.
  await expect(log(page).locator('[data-system="call"]').last()).toContainText(/cancelled/i);
});

test('a declined call offers the voice message at once', async ({ page }) => {
  await openChat(page, 'Lena', 'decline');
  await page.getByRole('button', { name: 'Call Lena' }).click();
  const screen = page.getByRole('dialog', { name: 'Call with Lena' });
  // The call screen closes at once; the prompt stays in the chat until you choose.
  await expect(voiceButton(page)).toBeVisible({ timeout: 10_000 });
  await expect(screen).toHaveCount(0);
  await page.waitForTimeout(3500);
  await expect(voiceButton(page)).toBeVisible();
  await expect(page.getByRole('button', { name: 'Close' })).toBeVisible();
  await voiceButton(page).click();
  await expect(page.getByRole('timer', { name: 'Recording time' })).toBeVisible({ timeout: 10_000 });
  await page.getByRole('button', { name: 'Cancel recording' }).click();
});

test('an answered call never offers it', async ({ page }) => {
  await openChat(page, 'Lena', 'answer');
  await page.getByRole('button', { name: 'Call Lena' }).click();
  const screen = page.getByRole('dialog', { name: 'Call with Lena' });
  await expect(screen.getByRole('status')).toHaveText(/^0:0\d$/, { timeout: 10_000 });
  await page.waitForTimeout(5500);
  await expect(voiceButton(page)).toHaveCount(0);
  await screen.getByRole('button', { name: 'End call' }).click();
  await expect(voiceButton(page)).toHaveCount(0);
});

test('a busy video call offers a video message: the front camera records, then the preview', async ({ page }) => {
  test.setTimeout(60_000);
  await openChat(page, 'Lena', 'busy');
  // Right-click (or press and hold) starts a video call.
  await page.getByRole('button', { name: 'Call Lena' }).click({ button: 'right' });
  await expect(videoButton(page)).toBeVisible({ timeout: 10_000 });
  await expect(voiceButton(page)).toHaveCount(0);
  await videoButton(page).click();
  const cam = page.getByRole('dialog', { name: 'Camera' });
  await expect(cam).toBeVisible();
  await expect(cam.getByText('Video message · up to 60 seconds')).toBeVisible();
  await expect(cam.getByRole('timer', { name: 'Recording time' })).toHaveCount(0);
  await cam.getByRole('button', { name: 'Start recording' }).click();
  await expect(cam.getByRole('timer', { name: 'Recording time' })).toBeVisible({ timeout: 15_000 });
  await page.waitForTimeout(1500); // a real recording needs frames
  await cam.getByRole('button', { name: 'Stop recording' }).click();
  await cam.getByRole('button', { name: 'Retake' }).click();
  await cam.getByRole('button', { name: 'Start recording' }).click();
  await expect(cam.getByRole('timer', { name: 'Recording time' })).toHaveText(/0:01/);
  await cam.getByRole('button', { name: 'Stop recording' }).click();
  await cam.getByRole('button', { name: 'Use video' }).click();
  await expect(cam).toHaveCount(0, { timeout: 15_000 });
  const composer = page.getByRole('dialog', { name: 'Send to Lena' });
  await expect(composer.getByLabel('Video preview')).toBeVisible();
  await composer.getByRole('button', { name: 'Send', exact: true }).click();
  await expect(log(page).getByRole('button', { name: /^Open video/ }).last()).toBeVisible();
});

test('a group call offers it while nobody has joined', async ({ page }) => {
  test.setTimeout(60_000);
  await page.goto('/?callAnswer=never#chats');
  const group = page.getByRole('button', { name: /^Open conversation with Friday Makers, group/ });
  await group.click();
  await log(page).waitFor();
  await page.getByRole('button', { name: 'Call Friday Makers' }).click();
  await expect(voiceButton(page)).toBeVisible({ timeout: 8000 });
  await voiceButton(page).click();
  await expect(page.getByRole('timer', { name: 'Recording time' })).toBeVisible({ timeout: 10_000 });
  await page.getByRole('button', { name: 'Cancel recording' }).click();
});

test('a group call someone joined never offers it', async ({ page }) => {
  test.setTimeout(60_000);
  await page.goto('/#chats');
  await page.getByRole('button', { name: /^Open conversation with Friday Makers, group/ }).click();
  await log(page).waitFor();
  await page.getByRole('button', { name: 'Call Friday Makers' }).click();
  await page.waitForTimeout(6000);
  await expect(voiceButton(page)).toHaveCount(0);
});

test('cancel after ringing: the screen closes at once, the chat prompts, the recorder opens', async ({ page }) => {
  await openChat(page, 'Lena', 'never');
  await page.getByRole('button', { name: 'Call Lena' }).click();
  const screen = page.getByRole('dialog', { name: 'Call with Lena' });
  await expect(voiceButton(page)).toBeVisible({ timeout: 10_000 });
  await screen.getByRole('button', { name: 'End call' }).click();
  await expect(screen).toHaveCount(0, { timeout: 1000 });
  await expect(voiceButton(page)).toBeVisible();
  await voiceButton(page).click();
  await expect(page.getByRole('timer', { name: 'Recording time' })).toBeVisible({ timeout: 10_000 });
  await page.getByRole('button', { name: 'Cancel recording' }).click();
});
