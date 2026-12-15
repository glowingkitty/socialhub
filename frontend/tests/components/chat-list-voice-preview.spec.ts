import { expect, test } from "@playwright/test";

// The chat list shows a voice message's transcript (docs/specs/voice-transcription.md "Previews").
// Apple: TranscriptionUITests.testChatListShowsTheVoiceMessagesTranscript; reference state
// `chats-voice-preview`.
const said = "Hey, are we still meeting at the workshop on Friday? I can bring the soldering station and the little lamp, just tell me when.";

test("a received voice message shows the mic, its length and the transcript", async ({ page }) => {
  await page.goto("/dev/preview/ChatListItem?chrome=0&variant=voiceTranscript");
  const excerpt = page.locator(".excerpt");
  await expect(excerpt).toHaveText(`🎤 0:07 · ${said}`);
  // At most two lines, cut with an ellipsis.
  const box = await excerpt.boundingBox();
  const line = await excerpt.evaluate((el) => parseFloat(getComputedStyle(el).lineHeight));
  expect(box!.height).toBeLessThanOrEqual(line * 2 + 1);
  // Screen readers hear it with the row.
  await expect(page.getByRole("button", { name: /Open conversation with Lena/ })).toHaveAccessibleDescription(`🎤 0:07 · ${said}`);
});

test("your own voice message shows your transcript too", async ({ page }) => {
  await page.goto("/dev/preview/ChatListItem?chrome=0&variant=voiceMine");
  await expect(page.locator(".excerpt")).toHaveText("🎤 0:23 · Bin gleich da, bring bitte die Gießkanne mit.");
});

test("without a transcript it says Voice message and the length", async ({ page }) => {
  await page.goto("/dev/preview/ChatListItem?chrome=0&variant=voiceUntranscribed");
  await expect(page.locator(".excerpt")).toHaveText("🎤 Voice message · 0:12");
});

test("the chat list shows each chat's voice message preview", async ({ page }) => {
  await page.goto("/dev/preview/pages/ChatsPage?chrome=0&variant=voiceList");
  await expect(page.locator("#chat-excerpt-christopher")).toHaveText(
    "🎤 0:07 · Hey, are we still meeting at the workshop on Friday? I can bring the soldering station and the little lamp, just tell me when you'll be there.");
  await expect(page.locator("#chat-excerpt-lena")).toHaveText("🎤 0:23 · Bin gleich da, bring bitte die Gießkanne mit. Wir fangen mit den Tomaten an.");
  await expect(page.locator("#chat-excerpt-makers")).toHaveText("🎤 Voice message · 0:12");
});


test("summary companions leave the original voice preview and time visible", async ({ page }) => {
  await page.goto("/dev/preview/ChatListItem?chrome=0&variant=voiceWithSummaries");
  await expect(page.locator(".excerpt")).toHaveText(`🎤 0:07 · ${said}`);
  await expect(page.locator(".chat-item time")).toHaveText("10:41");
});
