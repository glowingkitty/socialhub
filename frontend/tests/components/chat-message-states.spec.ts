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
    // While the menu is open the message shows as its lifted copy (the original is hidden). The menu
    // sits above or below it, wherever it fits, and never covers the status.
    const status = await page.getByTestId("chat-menu-preview").locator(".message-status").boundingBox();
    const menu = await page.getByRole("dialog", { name: "Message actions" }).locator(".focus-menu-panel").boundingBox();
    expect(status).not.toBeNull();
    expect(menu).not.toBeNull();
    const clear = menu!.y >= status!.y + status!.height - 0.5 || menu!.y + menu!.height <= status!.y + 0.5;
    expect(clear, `menu ${JSON.stringify(menu)} covers status ${JSON.stringify(status)}`).toBe(true);
    await action.click();
    await expect(page.locator("body")).toHaveAttribute("data-action", "delete:");
  });
}
