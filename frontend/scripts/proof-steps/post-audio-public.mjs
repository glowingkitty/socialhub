// Marco, 13 Dec 2026: the first post for Everyone with an audio clip asks once in a bottom sheet
// (audio, transcript only, or cancel); Settings → Privacy shows the choice and resets it.
// The demo account cannot post to Everyone, so the composer part uses its preview (public, with a
// recorded clip and its on-device transcript); the real flow is tests/real/post-public-audio.spec.ts.
export default async (page, { width, caption, checkpoint }) => {
  const home = page.url();
  await page.goto(new URL(`/dev/preview/PostComposer?variant=publicAudioClip&width=${width}&chrome=0`, home).href);
  await page.locator('[data-preview-ready="true"]').waitFor({ state: "attached" });
  const composer = page.locator("[data-post-composer]");
  caption("A post for Everyone with a recorded clip and its editable transcript.");
  await page.waitForTimeout(1200);
  await checkpoint("public-clip-draft");
  await composer.getByRole("button", { name: "Post", exact: true }).click();
  const sheet = page.getByRole("dialog", { name: "Audio for Everyone", exact: true });
  await sheet.waitFor();
  caption("The first time: anyone can hear and download it, and voices can be copied by AI.");
  await page.waitForTimeout(1500);
  await checkpoint("public-audio-notice");
  await sheet.getByRole("button", { name: "Cancel", exact: true }).click();
  await sheet.waitFor({ state: "detached" });
  caption("Cancel keeps the draft and its clip.");
  await page.waitForTimeout(1000);
  await composer.getByRole("button", { name: "Post", exact: true }).click();
  await sheet.waitFor();
  await page.waitForTimeout(600);
  await sheet.getByRole("button", { name: "Post transcript only" }).click();
  await sheet.waitFor({ state: "detached" });
  caption("Transcript only: the clip stays off the post, its words join the text.");
  await page.waitForTimeout(1500);

  await page.goto(home);
  const opener = page.locator('button[aria-label="Open menu"]:visible,button[aria-label="Open settings"]:visible').first();
  await opener.click();
  const menu = page.getByRole("dialog", { name: "Settings" });
  await menu.getByRole("button", { name: "Privacy and security", exact: true }).click();
  const setting = menu.getByRole("group", { name: "Audio in posts for Everyone" });
  await setting.scrollIntoViewIfNeeded();
  caption("Settings → Privacy shows the choice; Ask me again resets it.");
  await page.waitForTimeout(1500);
  await checkpoint("privacy-setting");
};
