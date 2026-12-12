export default async function (page, { checkpoint, armAudio }) {
  await page.goto(new URL("/dev/preview/pages/ChatsPage?chrome=0&variant=unreadPlayback", page.url()).href);
  const first = page.locator('[data-message-id="first-unread-voice"]');
  const second = page.locator('[data-message-id="second-unread-voice"]');
  const text = page.locator('[data-message-id="voice-boundary"]');
  const audio = "audio[data-read-aloud-audio]";
  await first.getByRole("button", { name: "Speak message" }).click();
  const consent = page.getByRole("dialog", { name: "Download speech model?" });
  await consent.waitFor();
  const voice = await armAudio(audio);
  await consent.getByRole("button", { name: "Download" }).click();
  await first.getByRole("button", { name: "Stop speaking" }).waitFor({ timeout: 180_000 });
  await checkpoint("first-unread");
  await voice();

  await second.and(page.locator("[data-playback-current]")).waitFor({ state: "attached" });
  const speech = await armAudio(audio);
  await text.getByRole("button", { name: "Stop speaking" }).waitFor();
  await checkpoint("synthesized");
  await speech();
}
