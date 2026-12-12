import { expect } from "@playwright/test";

// A post photo that could not be loaded (Marco, 12 Dec 2026): the card says so with Try again
// instead of a grey placeholder, and Try again loads it.
export default async function (page, { caption, checkpoint }) {
  const note = page.getByRole("group", { name: "Photo or video not available" });
  await expect(note).toBeVisible({ timeout: 20_000 });
  caption("A post photo that could not be loaded says so, with Try again.");
  await checkpoint("unavailable");
  await page.waitForTimeout(2200);
  await note.getByRole("button", { name: "Try again" }).click();
  await expect(note).toHaveCount(0, { timeout: 20_000 });
  caption("Try again loads the photo.");
  await checkpoint("loaded");
  await page.waitForTimeout(2200);
}
