import { expect } from "@playwright/test";

export default async function (page, { checkpoint, caption, armAudio }) {
  const base = page.url();
  const link = page.getByRole("link", { name: /SocialHub Preview/ });
  await expect(link).toHaveAttribute("href", "https://testflight.apple.com/join/fhNxjpA7");
  await link.focus();
  caption("The People header links to the TestFlight beta.");
  await checkpoint("testflight");

  const nav = page.getByRole("navigation", { name: "Main navigation" });
  await nav.getByRole("link", { name: "Spaces", exact: true }).click();
  await expect(nav.getByRole("link", { name: "Spaces", exact: true })).toHaveAttribute("aria-current", "page");
  const widths = await nav.locator("a").evaluateAll((tabs) => tabs.map((tab) => tab.offsetWidth));
  expect(widths).toHaveLength(5);
  expect(Math.max(...widths) - Math.min(...widths)).toBeLessThanOrEqual(1);
  caption("Spaces uses the same tab width as People, Posts, Events and Chats.");
  await checkpoint("tabs");

  await page.goto(new URL("/dev/preview/pages/ChatsPage?chrome=0&variant=unreadPlayback", base).href);
  const voice = page.locator('[data-message-id="first-unread-voice"]');
  const incoming = page.locator('[data-message-id="voice-boundary"]');
  await incoming.locator(".bubble").click({ button: "right" });
  await page.getByRole("button", { name: "Speak message", exact: true }).click();
  const sheet = page.getByRole("dialog", { name: "Read aloud", exact: true });
  await expect(sheet).toContainText("iPhone, iPad and Mac");
  await expect(sheet.getByRole("link", { name: "Get the app" }))
    .toHaveAttribute("href", "https://testflight.apple.com/join/fhNxjpA7");
  caption("The received message opens a blurred sheet with the TestFlight link.");
  await sheet.evaluate((dialog) => Promise.all(dialog.getAnimations().map((animation) => animation.finished)));
  await checkpoint("read-aloud");
  await page.waitForTimeout(2000); // Keep the invitation readable in the recording.
  await sheet.getByRole("button", { name: "Close", exact: true }).click();
  const clip = await armAudio('[data-message-id="first-unread-voice"] audio');
  await voice.getByRole("button", { name: "Play voice message" }).click();
  await expect(voice.getByRole("button", { name: "Pause voice message" })).toBeVisible();
  caption("The voice message plays its original recording.");
  await checkpoint("voice");
  await clip();
}
