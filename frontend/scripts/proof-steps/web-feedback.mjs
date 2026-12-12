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
  const widths = await nav.locator("a").evaluateAll((tabs) => tabs.map((tab) => tab.getBoundingClientRect().width));
  expect(widths).toHaveLength(5);
  expect(Math.max(...widths) - Math.min(...widths)).toBeLessThan(0.1);
  caption("Spaces uses the same tab width as People, Posts, Events and Chats.");
  await checkpoint("tabs");

  await page.goto(new URL("/dev/preview/pages/ChatsPage?chrome=0&variant=unreadPlayback", base).href);
  const voice = page.locator('[data-message-id="first-unread-voice"]');
  await expect(page.getByRole("button", { name: "Speak message", exact: true })).toHaveCount(0);
  const clip = await armAudio('[data-message-id="first-unread-voice"] audio');
  await voice.getByRole("button", { name: "Play voice message" }).click();
  await expect(voice.getByRole("button", { name: "Pause voice message" })).toBeVisible();
  caption("The voice message plays its recording. The text message has no speech download control.");
  await checkpoint("voice");
  await clip();
}
