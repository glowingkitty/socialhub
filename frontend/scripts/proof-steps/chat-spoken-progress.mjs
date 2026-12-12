export default async function (page, { checkpoint, armAudio }) {
  await page.goto(new URL("/dev/preview/MessageBubble?chrome=0&variant=older", page.url()).href);
  await page.locator("time[datetime]").waitFor();
  await checkpoint("older-message");

  await page.goto(new URL("/dev/preview/ChatListItem?chrome=0&variant=older", page.url()).href);
  await page.locator("time[datetime]").waitFor();
  await checkpoint("older-list-timestamp");

  await page.goto(new URL("/dev/preview/ChatFiles?chrome=0", page.url()).href);
  const clip = await armAudio(".cf-voice audio");
  await page.getByRole("button", { name: "Play voice message" }).click();
  const spoken = page.getByLabel("Transcript").locator(".spoken-text");
  await spoken.filter({ hasText: /Bin/ }).waitFor();
  await checkpoint("voice-in-progress");
  await spoken.filter({ hasText: "Bin gleich da, bring die Lampe mit!" }).waitFor();
  await checkpoint("voice-complete");
  await clip();
}
