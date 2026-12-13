import { expect } from "@playwright/test";
import { fileURLToPath } from "node:url";

// iPhone-style clips in the composer (run with --browser webkit): an HEVC MOV with a portrait
// rotation and an H.264 MP4 are prepared with an upright poster, no "couldn't be played" error.
const clip = (name) => fileURLToPath(new URL(`../../tests/fixtures/video/${name}`, import.meta.url));

export default async function iphoneVideo(page, { caption, checkpoint }) {
  const composer = page.getByRole("form", { name: "Create a post" });
  const input = composer.locator("input[data-post-attachment]");
  const remove = composer.getByRole("button", { name: /^Remove/ }).first();
  for (const [name, label, state] of [
    ["iphone-hevc.mov", "HEVC MOV from an iPhone camera (portrait)", "hevc"],
    ["h264.mp4", "H.264 MP4", "h264"],
  ]) {
    await input.setInputFiles(clip(name));
    caption(`${label}: preparing on this device.`);
    await expect(composer.getByAltText("Video preview")).toBeVisible({ timeout: 30000 });
    await expect(composer.getByRole("alert")).toHaveCount(0);
    await expect(composer.getByText(/^0:0\d$/)).toBeVisible();
    caption(`${label}: ready, upright poster and duration, no error.`);
    await page.waitForTimeout(900);
    await checkpoint(state);
    if (state === "hevc") {
      await remove.click();
      await expect(composer.getByAltText("Video preview")).toHaveCount(0);
    }
  }
  await page.waitForTimeout(900);
}
