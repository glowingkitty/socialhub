import { expect, test } from "@playwright/test";

test("contact recovery previews repair and confirmed removal", async ({ page }) => {
  await page.goto("/dev/preview/ContactRecovery?chrome=0");
  await expect(page.getByRole("heading", { name: "Contact data recovery" })).toBeVisible();
  await page.getByRole("button", { name: "Repair data" }).click();
  await expect(page.getByRole("status")).toHaveText("Local contacts checked and repaired.");
  await page.getByRole("button", { name: "Reset imported contacts" }).click();
  await page.getByRole("button", { name: "Cancel" }).click();
  await expect(page.getByRole("button", { name: "Remove imported contacts" })).toHaveCount(0);
  await page.getByRole("button", { name: "Reset imported contacts" }).click();
  await page.getByRole("button", { name: "Remove imported contacts" }).click();
  await expect(page.getByRole("status")).toHaveText("Imported contacts reset.");
});
