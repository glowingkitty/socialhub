import { expect, test } from "@playwright/test";
import { preview } from "../helpers";

// Voice messages play on the app's one player at the app root (Marco, 15 Dec 2026).
const player = (page: import("@playwright/test").Page) => page.locator("audio[data-voice-player]");

test("opens at the first unread message and plays consecutive voice messages only", async ({ page }) => {
  await preview(page, "pages/ChatsPage", "unreadPlayback");
  const log = page.getByRole("log", { name: "Messages" });
  const first = log.locator('[data-message-id="first-unread-voice"]');
  const second = log.locator('[data-message-id="second-unread-voice"]');
  const third = log.locator('[data-message-id="third-unread-voice"]');
  const divider = log.getByText("14 new messages", { exact: true });
  await expect(divider).toBeInViewport();
  await expect(first).toBeInViewport();
  await expect(first.getByRole("button", { name: "Read aloud", exact: true })).toHaveCount(0);
  await expect(log.getByText("Later message 10", { exact: true })).not.toBeInViewport();
  await first.getByRole("button", { name: "Play voice message" }).click();
  await expect(player(page)).toHaveJSProperty("paused", false);
  await expect(player(page)).toHaveAttribute("data-voice-message", "first-unread-voice");
  await expect(first).toHaveAttribute("aria-current", "true");
  await log.evaluate((element) => { element.scrollTop = element.scrollHeight; });
  await expect(second).not.toBeInViewport();
  await expect(player(page)).toHaveAttribute("data-voice-message", "second-unread-voice");
  await expect(player(page)).toHaveJSProperty("paused", false);
  await expect(second).toHaveAttribute("aria-current", "true");
  await expect(second).toBeInViewport();
  await expect(log.locator("[data-playback-current]")).toHaveCount(0, { timeout: 5000 });
  await expect(player(page)).toHaveAttribute("data-voice-message", "second-unread-voice");
  await expect(player(page)).toHaveJSProperty("paused", true);
  await expect(third).not.toHaveAttribute("aria-current", "true");
});

test("pausing a voice message cancels automatic continuation", async ({ page }) => {
  await preview(page, "pages/ChatsPage", "unreadPlayback");
  const first = page.locator('[data-message-id="first-unread-voice"]');
  await first.getByRole("button", { name: "Play voice message" }).click();
  await expect(player(page)).toHaveJSProperty("paused", false);
  await first.getByRole("button", { name: "Pause voice message" }).click();
  await expect(player(page)).toHaveJSProperty("paused", true);
  await expect(page.locator("[data-playback-current]")).toHaveCount(0);
  await expect(player(page)).toHaveAttribute("data-voice-message", "first-unread-voice");
});
