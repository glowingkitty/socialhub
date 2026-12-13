import { expect, test } from "@playwright/test";

test.beforeEach(async ({ page }) => {
  await page.goto("/#chats");
  await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
});

test("Send stays tappable while the complete inline scheduling tip is visible", async ({ page }) => {
  const composer = page.locator(".composer-wrap");
  const field = composer.getByRole("textbox", { name: "Message", exact: true });
  const send = composer.getByRole("button", { name: "Send", exact: true });
  const tip = composer.getByTestId("schedule-hold-hint");
  await field.fill("I can bring the spare lamp.");
  await expect(tip).toContainText("Tip: press and hold Send to schedule.");
  await expect(tip).toBeVisible();
  expect(await tip.evaluate((card) =>
    card.getBoundingClientRect().bottom <= card.nextElementSibling!.getBoundingClientRect().top,
  )).toBe(true);
  await send.click();
  await expect(page.getByRole("log", { name: "Messages" })).toContainText("I can bring the spare lamp.");
  await expect(tip).toHaveCount(0);

  await field.fill("And an extension cord.");
  await tip.getByRole("button", { name: "Close", exact: true }).click();
  await expect(tip).toHaveCount(0);
  await page.reload();
  const chat = page.getByRole("button", { name: /^Open conversation with Christopher/ }).first();
  if (await chat.isVisible()) await chat.click();
  await field.fill("See you soon.");
  await expect(send).toBeEnabled();
  await expect(tip).toHaveCount(0);
});

test("successful scheduling retires the tip but opening the sheet does not", async ({ page }) => {
  const composer = page.locator(".composer-wrap");
  const field = composer.getByRole("textbox", { name: "Message", exact: true });
  const send = composer.getByRole("button", { name: "Send", exact: true });
  const tip = composer.getByTestId("schedule-hold-hint");
  await field.fill("The meeting starts at noon.");
  await expect(tip).toBeVisible();
  await send.press("Shift+F10");
  const editor = page.getByRole("dialog", { name: "Schedule message", exact: true });
  await expect(editor).toBeVisible();
  await editor.getByRole("button", { name: "Close", exact: true }).click();
  await expect(tip).toBeVisible();
  await send.press("Shift+F10");
  await editor.getByRole("button", { name: "Schedule", exact: true }).click();
  const list = page.getByRole("dialog", { name: "Scheduled messages", exact: true });
  await expect(list.getByText("The meeting starts at noon.")).toBeVisible();
  await list.getByRole("button", { name: "Close", exact: true }).click();
  await field.fill("A new draft.");
  await expect(tip).toHaveCount(0);
});
