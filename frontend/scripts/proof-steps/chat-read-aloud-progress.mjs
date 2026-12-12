export default async function (page, { checkpoint, armAudio }) {
  const message = page.locator('[data-message-id="voice-boundary"]');
  const speak = message.getByRole("button", { name: "Speak message" });
  await speak.click();
  const consent = page.getByRole("dialog", { name: "Download speech model?" });
  await consent.waitFor();
  const clip = await armAudio("audio[data-read-aloud-audio]");
  await consent.getByRole("button", { name: "Download" }).click();
  const spoken = message.locator(".spoken-text");
  await spoken.filter({ hasText: /That/ }).waitFor({ timeout: 240_000 });
  await checkpoint("speech-in-progress");
  await spoken.filter({ hasText: "That’s everything for the workshop." }).waitFor();
  await checkpoint("speech-complete");
  await clip();
}
