import { expect } from "@playwright/test";

const settled = page => page.evaluate(() => Promise.all(document.getAnimations()
  .filter(animation => Number.isFinite(animation.effect?.getComputedTiming().endTime))
  .map(animation => animation.finished.catch(() => {}))));

export default async function steps(page, { caption, checkpoint }) {
  await page.locator('.chat-item[aria-label*="Friday Makers"]').click();
  const log = page.getByRole("log", { name: "Messages" });
  const latest = page.getByRole("button", { name: "Jump to latest message" });
  const edited = log.locator('[data-message-id="makers-table"]');
  await expect(edited.locator(".message-author-avatar")).toBeInViewport();
  await expect(edited.locator("time")).toHaveText(/^Edited /);
  await expect(edited.getByRole("button", { name: "❤️ 2 reactions" })).toBeVisible();
  const colors = await log.locator('[data-message-id="makers-table"] strong, [data-message-id="makers-see-you"] strong')
    .evaluateAll(names => names.map(name => getComputedStyle(name).color));
  expect(new Set(colors).size).toBe(2);
  await expect(log.getByRole("link", { name: "https://example.com/repair-guide" })).toHaveAttribute("href", "https://example.com/repair-guide");
  await expect(latest).toHaveCount(0);
  caption("Group messages show sender photos, colored names, edit times, and reaction counts.");
  await settled(page);
  await checkpoint("group");
  await page.waitForTimeout(2100);

  const pin = page.getByRole("button", { name: "Jump to pinned message" });
  await expect(pin).toContainText("The workshop opens at six");
  caption("Tap the pinned banner to step through the pinned messages.");
  await pin.click();
  await expect(pin).toContainText("Use the courtyard entrance");
  await expect(log.locator('[data-message-id="makers-door"]')).toBeInViewport();
  await expect(latest).toBeVisible();
  await page.waitForTimeout(850);
  await checkpoint("pins");
  await pin.click();
  await expect(pin).toContainText("The workshop opens at six");
  await page.waitForTimeout(1000);
  await pin.click();
  await page.waitForTimeout(850);
  caption("The down arrow returns to the latest messages and disappears at the bottom.");
  await latest.click();
  await expect(latest).toHaveCount(0);
  await page.waitForTimeout(1500);

  const message = edited.locator(".bubble");
  caption("Press and hold or right-click to focus a message and show its actions.");
  if (await page.evaluate(() => navigator.maxTouchPoints > 0)) {
    const box = await message.boundingBox();
    const cdp = await page.context().newCDPSession(page);
    await cdp.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: [{ x: box.x + box.width / 2, y: box.y + box.height / 2 }] });
    await expect(page.getByRole("dialog", { name: "Message actions" })).toBeVisible();
    await cdp.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
    await cdp.detach();
  } else {
    await message.click({ button: "right" });
  }
  const menu = page.getByRole("dialog", { name: "Message actions" });
  await expect(menu.locator(".chat-focused-message")).toContainText("I’ve saved a table");
  await expect(menu.getByRole("button", { name: "Reply" })).toBeInViewport();
  await expect(menu.getByRole("button", { name: "Copy" })).toBeInViewport();
  await expect(menu).toHaveCSS("backdrop-filter", /blur/);
  await settled(page);
  await checkpoint("actions");
  await page.waitForTimeout(1800);
}
