import { expect, test } from "@playwright/test";

const notice = "Anyone can hear and download this audio, and voices can be copied by AI.";

test("a public post with a clip asks once in a sheet: audio, transcript only, or cancel", async ({ page }) => {
  await page.goto("/dev/preview/PostComposer?chrome=0&variant=publicAudioClip");
  const composer = page.locator("[data-post-composer]");
  const post = composer.getByRole("button", { name: "Post", exact: true });
  await post.click();
  const sheet = page.getByRole("dialog", { name: "Audio for Everyone", exact: true });
  await expect(sheet).toBeVisible();
  await expect(sheet).toContainText(notice);
  await expect(sheet.getByRole("button", { name: "Post with audio" })).toBeVisible();
  await expect(sheet.getByRole("button", { name: "Post transcript only" })).toBeVisible();

  // Cancel keeps the draft and its clip as they were.
  await sheet.getByRole("button", { name: "Cancel", exact: true }).click();
  await expect(sheet).toHaveCount(0);
  await expect(composer.getByRole("checkbox", { name: "Include audio" })).toBeChecked();

  // Transcript only posts without the clip (the real-backend check reads the stored post).
  await post.click();
  await sheet.getByRole("button", { name: "Post transcript only" }).click();
  await expect(sheet).toHaveCount(0);
  await expect(composer.getByRole("checkbox", { name: "Include audio", checked: true })).toHaveCount(0);
});

test("a clip for People I've met or Close friends posts without the public audio notice", async ({ page }) => {
  await page.goto("/dev/preview/PostComposer?chrome=0&variant=audioClip");
  const composer = page.locator("[data-post-composer]");
  await composer.getByRole("button", { name: "Post", exact: true }).click();
  await expect(page.getByText(notice)).toHaveCount(0);
});
