export default async function (page, { checkpoint, armAudio }) {
  const message = page.locator('[data-message-id="speech-progress"]');
  const speak = message.getByRole("button", { name: "Speak message" });
  await speak.click();
  const consent = page.getByRole("dialog", { name: "Download speech model?" });
  await consent.waitFor();
  const clip = await armAudio("audio[data-read-aloud-audio]");
  await consent.getByRole("button", { name: "Download" }).click();
  const spoken = message.locator(".spoken-text");
  await spoken.filter({ hasText: /Bring/ }).waitFor({ timeout: 90_000 });
  await checkpoint("speech-in-progress");
  await spoken.filter({ hasText: "Bring the little lamp to the workshop." }).waitFor();
  await checkpoint("speech-complete");
  await clip();
}
