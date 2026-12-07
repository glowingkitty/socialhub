import { expect } from "@playwright/test";

export default async function steps(page, { caption, checkpoint, device }) {
  const base = new URL(page.url()).origin;
  const show = (component, variant) => page.goto(`${base}/dev/preview/${component}?chrome=0&variant=${variant}`);
  for (const [variant, text, note] of [
    ["photoCaption", "📷 Look at this", "The chat list shows the photo icon alongside the caption."],
    ["videoOnly", "🎥 Video", "A captionless video has its own icon and label."],
    ["fileCaption", "📎 Workshop plan", "A file caption keeps the attachment icon."],
    ["deleted", "🗑 Message deleted", "The deleted message has a muted italic preview and a bin icon."],
  ]) {
    await show("ChatListItem", variant);
    await expect(page.locator(".excerpt")).toHaveText(text);
    caption(note);
    await checkpoint(variant.toLowerCase());
    await page.waitForTimeout(1200);
  }
  await show("MessageBubble", "deleted");
  await expect(page.locator(".deleted-message")).toHaveCSS("font-style", "italic");
  caption("The deleted message is also distinct inside the conversation.");
  await checkpoint("deleted-bubble");
  await page.waitForTimeout(1400);

  await show("ChatMessageActions", "failed");
  const row = page.locator(".chat-message-row");
  await expect(row).toBeVisible();
  await page.evaluate(() => window.addEventListener("chat-preview-dialog", (event) => {
    document.body.dataset.action = event.detail;
  }));
  if (device === "phone") {
    const box = await row.locator(".bubble").boundingBox();
    const session = await page.context().newCDPSession(page);
    await session.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: [{ x: box.x + box.width / 2, y: box.y + box.height / 2 }] });
    await expect(page.getByRole("button", { name: "Delete", exact: true })).toBeVisible();
    await session.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
  } else {
    await row.locator(".bubble").click({ button: "right" });
  }
  const action = page.getByRole("button", { name: "Delete", exact: true });
  await expect(action).toBeVisible();
  caption(device === "phone" ? "Long-press opens Delete on an unsent message." : "Right-click opens Delete on an unsent message.");
  await checkpoint("unsent-menu");
  await page.waitForTimeout(1500);
  await action.click();
  await expect(page.locator("body")).toHaveAttribute("data-action", "delete:");

  await page.goto(`${base}/#chats`);
  await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
  const log = page.getByRole("log", { name: "Messages" });
  await expect(log).toBeVisible();
  const original = "Workshop starts at six.";
  await page.getByRole("textbox", { name: "Message", exact: true }).fill(original);
  await page.getByRole("button", { name: "Send", exact: true }).click();
  const sent = log.locator(".chat-message-row").filter({ hasText: original });
  await expect(sent).toBeVisible();
  await sent.press("Shift+F10");
  await page.getByRole("button", { name: "Delete", exact: true }).click();
  const dialog = page.getByRole("dialog", { name: "Delete messages" });
  caption("Deleting a sent message for everyone replaces its text in this conversation.");
  await dialog.getByRole("button", { name: "Delete for everyone" }).click();
  await expect(log.locator(".deleted-message").last()).toContainText("This message was deleted");
  await expect(log.getByText(original, { exact: true })).toHaveCount(0);
  await checkpoint("conversation-deleted");

}
