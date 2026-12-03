import { expect } from "@playwright/test";

export default async function steps(page, { device, caption, checkpoint }) {
  await page.locator('.chat-item[aria-label*="Christopher"]').click();
  const row = page.locator('.chat-message-row[tabindex="0"]').last();
  await row.scrollIntoViewIfNeeded();
  const menu = page.getByRole("dialog", { name: "Message actions" });
  if (device === "phone") {
    const box = await row.boundingBox();
    const touch = await page.context().newCDPSession(page);
    await touch.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: [{ x: box.x + box.width / 2, y: box.y + box.height / 2 }] });
    await expect(menu).toBeVisible();
    await touch.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
    await touch.detach();
  } else {
    await row.click({ button: "right" });
    await expect(menu).toBeVisible();
  }
  caption("The message menu opens with reactions above the vertical actions.");
  await expect(menu.getByRole("button", { name: "Reply", exact: true })).toBeVisible();
  await checkpoint("message-actions");
  await menu.getByRole("button", { name: "Heart", exact: true }).click();
  await expect(menu).toHaveCount(0);
  const reacted = row.getByRole("button", { name: /Remove your ❤️ reaction/ });
  await expect(reacted).toBeVisible();
  caption("Tap your reaction to remove it directly.");
  await reacted.click();
  await expect(reacted).toHaveCount(0);

  await page.getByRole("navigation", { name: "Main navigation" }).getByRole("link", { name: "Posts" }).click();
  const options = page.getByRole("button", { name: "Post options", exact: true }).first();
  await options.scrollIntoViewIfNeeded();
  const box = await options.boundingBox();
  await options.click();
  const postMenu = page.getByRole("menu", { name: "Post options" });
  await expect(postMenu).toBeVisible();
  caption("The post options open over a dimmed background.");
  await checkpoint("post-options");
  await page.mouse.click(box.x + box.width / 2, box.y + box.height / 2);
  await expect(postMenu).toHaveCount(0);
  caption("Tap the same spot again to close the post options.");
}
