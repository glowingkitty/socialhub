export default async function (page, { checkpoint, armAudio }) {
  await page.goto(new URL("/dev/preview/pages/ChatsPage?chrome=0&variant=unreadPlayback", page.url()).href);
  const first = page.locator('[data-message-id="first-unread-voice"]');
  const second = page.locator('[data-message-id="second-unread-voice"]');
  await page.locator(".chat-unread-divider").waitFor();
  await checkpoint("first-unread");

  const firstAudio = await armAudio('[data-message-id="first-unread-voice"] audio');
  await first.getByRole("button", { name: "Play voice message" }).click();
  await first.locator("audio").waitFor({ state: "attached" });
  const firstClip = firstAudio();
  const secondAudio = await armAudio('[data-message-id="second-unread-voice"] audio');
  await second.and(page.locator("[data-playback-current]")).waitFor();
  await second.locator("audio").waitFor({ state: "attached" });
  const secondClip = secondAudio();
  await checkpoint("playing-voice");

  await Promise.all([firstClip, secondClip]);
  await page.locator("[data-playback-current]").waitFor({ state: "detached" });
  if (await page.locator('[data-message-id="third-unread-voice"] audio').count()) {
    throw new Error("An intervening text message must stop autoplay.");
  }
}
