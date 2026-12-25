import { inNewLook } from '../refined';
import { expect, test, type Page } from '@playwright/test';
import { camera, fakeCameraFile } from '../contact-helpers';

// Marco, 6 Dec 2026: a camera button in the chat composer, between the sticker/emoji button and
// the microphone (Signal's layout). Tap the shutter for a photo, hold it (or use Video) to
// record; the result goes into the normal media preview and the end-to-end encrypted send path.
// The browser's fake capture device plays the camera. Apple: ChatCameraUITests (written, not run
// on the Mac; checked in the simulator).

const fake = fakeCameraFile('chat-camera', 'camera');
const log = (page: Page) => page.getByRole('log', { name: 'Messages' });
const cameraButton = (page: Page) => page.getByRole('button', { name: 'Take a photo or video' });
/** The refined design keeps the camera behind the plus. */
async function openCamera(page: Page) {
  if (await inNewLook(page)) await page.locator('.composer').getByRole('button', { name: 'Add', exact: true }).click();
  await cameraButton(page).click();
}
async function open(page: Page) {
  await page.goto('/#chats');
  await page.getByRole('button', { name: /^Open conversation with Christopher/ }).first().click();
  await log(page).waitFor();
}

test.use({ ...camera(fake), permissions: ['camera', 'microphone'] });

{

  test('stands where the design has it, and stays out of the way while typing', async ({ page }) => {
    await open(page);
    if (await inNewLook(page)) {
      // First behind the plus, next to nothing but the field's own buttons; typing leaves it there.
      const camera = page.locator('.composer-action-options').getByRole('button').first();
      await expect(cameraButton(page)).toHaveCount(0);
      await page.locator('.composer').getByRole('button', { name: 'Add', exact: true }).click();
      await expect(camera).toHaveAccessibleName('Take a photo or video');
      await page.locator('.composer').getByRole('button', { name: 'Close', exact: true }).click();
      await page.getByRole('textbox', { name: 'Message' }).fill('hello');
      await expect(cameraButton(page)).toHaveCount(0);
      return;
    }
    const x = async (name: string | RegExp) => (await page.getByRole('button', { name }).boundingBox())!.x;
    await expect(cameraButton(page)).toBeVisible();
    const [emoji, cam, mic] = [await x('Show emoji and stickers'), await x('Take a photo or video'), await x('Record a voice message')];
    expect(emoji).toBeLessThan(cam);
    expect(cam).toBeLessThan(mic);
    await page.getByRole('textbox', { name: 'Message' }).fill('hello');
    await expect(cameraButton(page)).toHaveCount(0);
    await page.getByRole('textbox', { name: 'Message' }).fill('');
    await expect(cameraButton(page)).toBeVisible();
  });

  test('a tap takes a photo that opens in the media preview and sends', async ({ page }) => {
    test.setTimeout(90_000);
    await open(page);
    await openCamera(page);
    const cam = page.getByRole('dialog', { name: 'Camera' });
    await expect(cam).toBeVisible();
    const shutter = cam.getByRole('button', { name: 'Take a photo' });
    await expect(shutter).toBeEnabled({ timeout: 15_000 });
    await shutter.click();
    await expect(cam).toHaveCount(0);
    const preview = page.getByRole('dialog', { name: 'Send to Christopher' });
    await expect(preview.getByRole('img', { name: 'Photo preview' })).toBeVisible();
    await preview.getByRole('textbox', { name: 'Caption' }).fill('Taken just now');
    await preview.getByRole('button', { name: 'Send', exact: true }).click();
    await expect(log(page).locator('.cm-grid').last()).toBeVisible({ timeout: 30_000 });
    await expect(log(page).getByText('Taken just now')).toBeVisible();
  });

  test('Video mode records and stops, then goes to the preview', async ({ page }) => {
    test.setTimeout(90_000);
    await open(page);
    await openCamera(page);
    const cam = page.getByRole('dialog', { name: 'Camera' });
    await cam.getByRole('button', { name: 'Video', exact: true }).click();
    const start = cam.getByRole('button', { name: 'Start recording' });
    await expect(start).toBeEnabled({ timeout: 15_000 });
    await start.click();
    await expect(cam.getByRole('timer', { name: 'Recording time' })).toBeVisible();
    await page.waitForTimeout(1500); // a real recording needs frames
    await cam.getByRole('button', { name: 'Stop recording' }).click();
    await expect(cam).toHaveCount(0, { timeout: 15_000 });
    await expect(page.getByRole('dialog', { name: 'Send to Christopher' })).toBeVisible();
  });

  test('closing the camera stops every track', async ({ page }) => {
    await page.addInitScript(() => {
      const original = navigator.mediaDevices.getUserMedia.bind(navigator.mediaDevices);
      (window as unknown as { feeds: MediaStream[] }).feeds = [];
      navigator.mediaDevices.getUserMedia = async (constraints) => {
        const feed = await original(constraints);
        (window as unknown as { feeds: MediaStream[] }).feeds.push(feed);
        return feed;
      };
    });
    await open(page);
    await openCamera(page);
    const cam = page.getByRole('dialog', { name: 'Camera' });
    await expect(cam.getByRole('button', { name: 'Take a photo' })).toBeEnabled({ timeout: 15_000 });
    await cam.getByRole('button', { name: 'Close camera' }).click();
    await expect(cam).toHaveCount(0);
    const live = await page.evaluate(() => (window as unknown as { feeds: MediaStream[] }).feeds
      .flatMap((feed) => feed.getTracks()).filter((track) => track.readyState === 'live').length);
    expect(live).toBe(0);
  });
}

{
  test('says so and offers no shutter', async ({ page }) => {
    await page.addInitScript(() => {
      navigator.mediaDevices.getUserMedia = async () => { throw new DOMException('denied', 'NotAllowedError'); };
    });
    await open(page);
    await openCamera(page);
    const cam = page.getByRole('dialog', { name: 'Camera' });
    await expect(cam.getByRole('alert')).toContainText('Camera access was denied');
    await expect(cam.getByRole('button', { name: 'Take a photo' })).toBeDisabled();
    await cam.getByRole('button', { name: 'Close camera' }).click();
    await expect(cam).toHaveCount(0);
  });
}

test('no camera: the button is hidden', async ({ page }) => {
  await page.addInitScript(() => {
    navigator.mediaDevices.enumerateDevices = async () => [];
  });
  await open(page);
  await expect(page.getByRole('button', { name: 'Record a voice message' })).toBeVisible();
  await expect(cameraButton(page)).toHaveCount(0);
});
