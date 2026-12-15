import { expect, test } from "@playwright/test";

test("group pins cycle through the history and the latest button returns to the bottom", async ({ page }) => {
  await page.goto("/#chats");
  await page.locator('.chat-item[aria-label*="Friday Makers"]').click();
  const log = page.getByRole("log", { name: "Messages" });
  const pin = page.getByRole("button", { name: "Jump to pinned message" });
  const latest = page.getByRole("button", { name: "Jump to latest message" });
  const edited = log.locator('[data-message-id="makers-table"]');
  await expect(edited.getByRole("button", { name: "❤️ 2 reactions" })).toBeInViewport();
  await expect(edited.locator(".message-author-avatar")).toBeInViewport();
  await expect(edited.locator("time")).toHaveText(/ · Edited$/);
  await expect(latest).toHaveCount(0);
  await expect(pin).toContainText("The workshop opens at six");
  await pin.click();
  await expect(pin).toContainText("Use the courtyard entrance");
  await expect(log.locator('[data-message-id="makers-door"]')).toBeInViewport();
  await expect(latest).toBeVisible();
  await pin.click();
  await expect(pin).toContainText("The workshop opens at six");
  await expect(log.locator('[data-message-id="makers-start"]')).toBeInViewport();
  await pin.click();
  await latest.click();
  await expect(log.locator('[data-message-id="makers-see-you"]')).toBeInViewport();
  await expect(latest).toHaveCount(0);
});
