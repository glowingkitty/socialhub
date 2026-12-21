import { expect, test } from "@playwright/test";

test("the draft shows one editable post field and a removable audio player", async ({ page }) => {
  await page.goto("/dev/preview/PostComposer?chrome=0&variant=audioClip");
  const composer = page.locator("[data-post-composer]");
  const clip = composer.locator(".composer-audio");
  const remove = clip.getByRole("button", { name: "Remove audio clip" });
  const text = composer.getByRole("textbox", { name: "Your post" });
  await expect(clip.getByRole("button", { name: "Play audio clip" })).toBeVisible();
  const seek = clip.getByRole("slider", { name: "Voice message position" });
  await expect(seek).toBeVisible();
  await expect(seek).toHaveCSS("opacity", "0");
  await expect(clip.getByText("0:07", { exact: true })).toHaveCount(1);
  await expect(composer.getByRole("textbox")).toHaveCount(1);
  await expect(text).toHaveValue("Notes from the garden.\n\nThe first seedlings are ready to move outside.");
  await expect.poll(() => text.evaluate((field) => field.clientHeight >= field.scrollHeight)).toBe(true);
  await text.fill("The seedlings are ready.");
  await remove.click();
  await expect(clip).toHaveCount(0);
  await expect(text).toHaveValue("The seedlings are ready.");
});
