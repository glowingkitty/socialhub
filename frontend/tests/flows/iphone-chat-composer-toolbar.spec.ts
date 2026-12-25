import { inNewLook } from '../refined';
import { expect, test } from "@playwright/test";

test("chat tools scroll beside one toggle and Send replaces the microphone", async ({ page }) => {
  await page.addInitScript(() => {
    Object.defineProperty(navigator.mediaDevices, "enumerateDevices", { value: async () => [{ kind: "videoinput" }] });
  });
  await page.setViewportSize({ width: 320, height: 750 });
  await page.goto("/#chats");
  await page.getByRole("button", { name: /^Open conversation with Christopher/ }).click();
  const composer = page.locator(".composer-wrap");
  const add = composer.getByRole("button", { name: "Add", exact: true });
  const close = composer.getByRole("button", { name: "Close", exact: true });
  const field = composer.getByRole("textbox", { name: "Message", exact: true });
  const mic = composer.locator("button.mic");
  const camera = composer.locator("button.camera");
  const input = composer.locator(".input-wrap");
  await expect(field).toBeVisible();
  await expect(mic).toBeVisible();
  // The refined row keeps the camera behind the plus, first in the strip.
  const refined = await inNewLook(page);
  if (refined) await expect(camera).toHaveCount(0);
  else await expect(camera).toBeVisible();
  await expect(input.locator("button.emoji")).toHaveCount(1);
  await expect(input.locator("button.camera, button.mic")).toHaveCount(0);
  await add.click();
  await expect(close).toHaveAttribute("aria-expanded", "true");
  await expect(field).toHaveCount(0);
  await expect(composer.getByRole("button", { name: "Share a place" })).toBeVisible();
  if (refined) await expect(composer.locator('.composer-action-options').getByRole('button').first()).toHaveAccessibleName('Take a photo or video');
  const strip = composer.locator(".composer-action-strip");
  expect(await strip.evaluate((element) => element.scrollWidth > element.clientWidth)).toBe(true);
  await composer.getByRole("button", { name: "Scheduled messages" }).click();
  const scheduled = composer.getByRole("dialog", { name: "Scheduled messages" });
  await expect(scheduled).toHaveAttribute("data-bottom-sheet", "");
  await scheduled.getByRole("button", { name: "Close", exact: true }).click();
  await add.click();
  await expect(composer.getByRole("dialog", { name: "Scheduled messages" })).toHaveCount(0);
  await close.click();
  await field.fill("Hello");
  await expect(mic).toHaveCount(0);
  await expect(camera).toHaveCount(0);
  await expect(composer.getByRole("button", { name: "Send", exact: true })).toBeVisible();
  await field.clear();
  await expect(mic).toBeVisible();
});
