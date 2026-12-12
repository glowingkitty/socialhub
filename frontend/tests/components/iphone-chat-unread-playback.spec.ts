import { expect, test } from "@playwright/test";
import { preview } from "../helpers";

test("opens at the first unread message and plays consecutive voice messages only", async ({ page }) => {
  await preview(page, "pages/ChatsPage", "unreadPlayback");
  const log = page.getByRole("log", { name: "Messages" });
  const first = log.locator('[data-message-id="first-unread-voice"]');
  const second = log.locator('[data-message-id="second-unread-voice"]');
  const third = log.locator('[data-message-id="third-unread-voice"]');
  const divider = log.getByText("Unread", { exact: true });
  await expect(divider).toBeInViewport();
  await expect(first).toBeInViewport();
  await expect(first.getByRole("button", { name: "Read aloud", exact: true })).toHaveCount(0);
  await expect(log.getByText("Later message 10", { exact: true })).not.toBeInViewport();
  await first.getByRole("button", { name: "Play voice message" }).click();
  await expect(first.locator("audio")).toHaveJSProperty("paused", false);
  await expect(first).toHaveAttribute("aria-current", "true");
  await log.evaluate((element) => { element.scrollTop = element.scrollHeight; });
  await expect(second).not.toBeInViewport();
  await expect(second.locator("audio")).toHaveJSProperty("paused", false);
  await expect(second).toHaveAttribute("aria-current", "true");
  await expect(second).toBeInViewport();
  await expect(log.locator("[data-playback-current]")).toHaveCount(0, { timeout: 5000 });
  await expect(third.locator("audio")).toHaveCount(0);
});

test("pausing a voice message cancels automatic continuation", async ({ page }) => {
  await preview(page, "pages/ChatsPage", "unreadPlayback");
  const first = page.locator('[data-message-id="first-unread-voice"]');
  await first.getByRole("button", { name: "Play voice message" }).click();
  await expect(first.locator("audio")).toHaveJSProperty("paused", false);
  await first.getByRole("button", { name: "Pause voice message" }).click();
  await expect(first.locator("audio")).toHaveJSProperty("paused", true);
  await expect(page.locator("[data-playback-current]")).toHaveCount(0);
  await expect(page.locator('[data-message-id="second-unread-voice"] audio')).toHaveCount(0);
});
