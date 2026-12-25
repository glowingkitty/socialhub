import { expect, test } from "@playwright/test";
import { camera, fakeCameraFile, INSTAGRAM_QR, mockPlaces } from "../contact-helpers";

test.use(camera(fakeCameraFile("refined-instagram", INSTAGRAM_QR)));

test("the refined scan page reads a code with the camera and releases it", async ({ page }) => {
  await mockPlaces(page);
  await page.addInitScript(() => {
    const open = navigator.mediaDevices.getUserMedia.bind(navigator.mediaDevices);
    const tracks: MediaStreamTrack[] = ((window as unknown as { tracks: MediaStreamTrack[] }).tracks = []);
    navigator.mediaDevices.getUserMedia = async (wanted) => { const stream = await open(wanted); tracks.push(...stream.getTracks()); return stream; };
  });
  await page.goto("/?design=refined&panel=share#people");
  await expect(page.locator(".share-code img")).toBeVisible();
  await page.getByRole("button", { name: "Scan", exact: true }).click();
  const form = page.getByRole("region", { name: "Enter a contact" });
  await expect(form.getByRole("button", { name: /Instagram linked:/ })).toBeVisible({ timeout: 20000 });
  const states = await page.evaluate(() => (window as unknown as { tracks: MediaStreamTrack[] }).tracks.map((track) => track.readyState));
  expect(states.length).toBeGreaterThan(0);
  expect(new Set(states)).toEqual(new Set(["ended"]));
});
