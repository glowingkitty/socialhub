import { expect } from "@playwright/test";

const fontSize = (locator) => locator.evaluate((element) => getComputedStyle(element).fontSize);

export default async (page, { checkpoint, caption }) => {
  const summary = page.locator(".message-summary-text");
  const button = page.locator(".message-summary-toggle");
  await expect(summary).toBeVisible();
  const summarySize = await fontSize(summary);
  caption("The voice message shows a summary at the same size as the transcript.");
  await page.waitForTimeout(1000);
  await checkpoint("voice-summary");
  await expect(button).toHaveText("Show transcript");
  await button.click();
  const transcript = page.getByLabel("Transcript");
  await expect(transcript).toContainText("key with the caretaker");
  expect(await fontSize(transcript)).toBe(summarySize);
  await expect(button).toHaveText("Show summary");
  caption("Show transcript opens the original words. Show summary switches back.");
  await page.waitForTimeout(1000);
  await checkpoint("voice-transcript");
  await button.click();
  await expect(summary).toBeVisible();

  await page.goto(new URL("/dev/preview/CallCard?chrome=0&variant=summary", page.url()).href);
  const card = page.locator(".call-card");
  await expect(card.locator(".call-card-summary")).toContainText("Gemma 4 E2B");
  caption("The call card credits the model that made its summary.");
  await page.waitForTimeout(1000);
  await checkpoint("call-summary");
  const callSize = await fontSize(card.locator(".call-summary-text"));
  const callToggle = card.locator(".call-transcript-toggle");
  await expect(callToggle).toHaveText("Show transcript");
  await callToggle.click();
  await expect(card.locator(".call-card-summary")).toHaveCount(0);
  await expect(callToggle).toHaveText("Show summary");
  expect(await fontSize(card.locator(".call-transcript-text").first())).toBe(callSize);
  caption("The call transcript replaces the summary and keeps the same text size.");
  await page.waitForTimeout(1000);
  await checkpoint("call-transcript");

  await page.goto(new URL("/dev/preview/ChatListItem?chrome=0&variant=voiceWithSummaries", page.url()).href);
  await expect(page.locator(".excerpt")).toHaveText(/^🎤 0:07 · Hey, are we still meeting/);
  caption("The chat list keeps the microphone, duration and original transcript preview.");
  await page.waitForTimeout(1000);
  await checkpoint("chat-list");
};
