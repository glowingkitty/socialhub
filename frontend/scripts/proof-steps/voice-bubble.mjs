// Proof: a voice message bubble shows two lines of its transcript; "Show more" opens the rest
// (Marco, 7 Dec 2026; docs/specs/voice-transcription.md "C. Voice messages").
export default async (page, { caption, checkpoint }) => {
  await page.goto(new URL("/dev/preview/ChatFiles?chrome=0&variant=long", page.url()).href);
  await page.getByLabel("Transcript").waitFor();
  await page.evaluate(() => document.fonts.ready);
  caption("Two lines of the transcript, Show more when it is longer");
  await page.waitForTimeout(1200);
  await checkpoint("two-lines");
  await page.getByRole("button", { name: "Show more" }).click();
  caption("Show more opens the whole transcript");
  await page.waitForTimeout(1400);
  await checkpoint("expanded");
  await page.getByRole("button", { name: "Show less" }).click();
  await page.waitForTimeout(900);
};
