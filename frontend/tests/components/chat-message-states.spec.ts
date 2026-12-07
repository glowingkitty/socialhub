import { expect, test } from "@playwright/test";

test("the chat list identifies attachments and deleted messages", async ({ page }) => {
  for (const [variant, label] of [
    ["photoCaption", "📷 Look at this"],
    ["videoOnly", "🎥 Video"],
    ["fileCaption", "📎 Workshop plan"],
    ["deleted", "🗑 Message deleted"],
  ]) {
    await page.goto(`/dev/preview/ChatListItem?chrome=0&variant=${variant}`);
    const preview = page.locator(".excerpt");
    await expect(preview).toHaveText(label);
    if (variant === "deleted") await expect(preview).toHaveCSS("font-style", "italic");
  }
  await page.goto("/dev/preview/MessageBubble?chrome=0&variant=deleted");
  const deleted = page.getByText("This message was deleted");
  await expect(deleted).toHaveCSS("font-style", "italic");
  await expect(deleted).toContainText("🗑");
});

for (const state of ["failed", "sending"]) {
  test(`an unsent ${state} message opens the delete action`, async ({ page }) => {
    await page.goto(`/dev/preview/ChatMessageActions?chrome=0&variant=${state}`);
    const row = page.locator(".chat-message-row");
    await expect(row).toBeVisible();
    await page.evaluate(() => {
      window.addEventListener("chat-preview-dialog", (event) => {
        document.body.dataset.action = (event as CustomEvent<string>).detail;
      });
    });
    await row.press("Shift+F10");
    const action = page.getByRole("button", { name: "Delete", exact: true });
    const status = await row.locator(".message-status").boundingBox();
    const menu = await page.getByRole("dialog", { name: "Message actions" }).locator(".focus-menu-panel").boundingBox();
    expect(status).not.toBeNull();
    expect(menu).not.toBeNull();
    expect(menu!.y).toBeGreaterThanOrEqual(status!.y + status!.height);
    await action.click();
    await expect(page.locator("body")).toHaveAttribute("data-action", "delete:");
  });
}
