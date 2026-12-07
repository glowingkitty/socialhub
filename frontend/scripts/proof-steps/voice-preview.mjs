// Proof: voice messages in the chat list show their transcript (docs/specs/voice-transcription.md
// "Previews"): received with the sender's transcript, sent by you, and one without a transcript.
export default async (page, { caption, checkpoint }) => {
  await page.goto(new URL("/dev/preview/pages/ChatsPage?chrome=0&variant=voiceList", page.url()).href);
  await page.locator("#chat-excerpt-christopher").waitFor();
  await page.evaluate(() => document.fonts.ready);
  caption("Voice messages show the start of their transcript, with the length");
  await page.waitForTimeout(1200);
  await checkpoint("list");
  await page.locator("#chat-excerpt-makers").scrollIntoViewIfNeeded();
  caption("Without a transcript yet: Voice message · 0:12");
  await page.waitForTimeout(1200);
};
