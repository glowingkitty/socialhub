import { expect, test } from "@playwright/test";

test("bare Signal import review is searchable and skips existing contacts", async ({ page }) => {
  await page.goto("/dev/preview/SignalImport?chrome=0&variant=review");
  await expect(page.getByRole("heading", { name: "Import from Signal" })).toBeVisible();
  await expect(page.getByText("2 contacts found")).toBeVisible();
  await expect(page.getByRole("checkbox", { name: /Iona Fable/ })).toBeDisabled();
  await page.getByRole("searchbox").fill("12025550101");
  await expect(page.getByText("Iona Fable")).toHaveCount(0);
  await page.getByRole("checkbox", { name: "Select all matches" }).check();
  await page.getByRole("button", { name: "Import selected (1)" }).click();
  await expect(page.getByRole("status")).toHaveText("1 contact added.");
});

test("bare import preview lets users choose Telegram and review eligible link updates", async ({ page }) => {
  await page.goto("/dev/preview/SignalImport?chrome=0");
  await expect(page.getByRole("heading", { name: "Import contacts" })).toBeVisible();
  await page.getByRole("button", { name: "Telegram", exact: true }).click();
  await expect(page.getByText(/On a computer/)).toContainText("Contacts list");
  await expect(page.getByText(/phone-number link/)).toBeVisible();
  await expect(page.locator(".preview-toolbar")).toHaveCount(0);
  await expect(page.locator(".signal-import").evaluate((element) => element.scrollWidth <= element.clientWidth)).resolves.toBe(true);

  await page.goto("/dev/preview/SignalImport?chrome=0&variant=telegramReview");
  const update = page.getByRole("checkbox", { name: /Juniper Vale.*Existing contact.*Add Telegram link/ });
  await expect(update).toBeEnabled();
  await expect(page.getByRole("checkbox", { name: /Iona Fable.*Already added/ })).toBeDisabled();
  await update.focus();
  await page.keyboard.press("Space");
  await page.getByRole("button", { name: "Import selected (1)" }).click();
  await expect(page.getByRole("status")).toHaveText("1 contact imported.");
});
