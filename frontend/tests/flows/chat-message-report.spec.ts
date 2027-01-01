import { expect, test } from "@playwright/test";

// docs/specs/report-evidence.md "Chats": someone else's message can be reported from its menu.

test("someone else's message can be reported from its menu, one's own can't", async ({ page }) => {
  await page.goto("/#chats");
  await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
  const log = page.getByRole("log", { name: "Messages" });
  const menu = page.getByRole("dialog", { name: "Message actions" });
  const own = log.locator('.chat-message-row[data-own="true"]').last();
  await own.click({ button: "right", position: { x: 20, y: 20 } });
  await expect(menu).toBeVisible();
  await expect(menu.getByRole("button", { name: "Report message" })).toHaveCount(0);
  await page.keyboard.press("Escape");
  await expect(menu).toHaveCount(0);

  const other = log.locator('.chat-message-row[data-own="false"]').filter({ has: page.locator(".bubble") }).last();
  await other.locator(".bubble").click({ button: "right" });
  await menu.getByRole("button", { name: "Report message" }).click();
  const dialog = page.getByRole("dialog", { name: "Report message" });
  await expect(dialog).toContainText("Nothing else from this chat is shared.");
  const send = dialog.getByRole("button", { name: "Send report" });
  await expect(send).toBeDisabled();
  await dialog.locator(".report-reason").first().click();
  await send.click();
  await expect(dialog).toHaveCount(0);
  await expect(page.getByText("Thanks for reporting. A person will look at it.")).toBeVisible();
});
