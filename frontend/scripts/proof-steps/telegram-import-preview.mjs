import { expect } from "@playwright/test";

export default async function preview(page, { caption }) {
  const errors = [];
  page.on("pageerror", (error) => errors.push(error));
  await expect(page.locator(".preview-toolbar")).toHaveCount(0);
  await expect(page.getByRole("heading", { name: "Import contacts" })).toBeVisible();
  caption("Choose Signal or Telegram in the shared importer.");
  await page.waitForTimeout(950);
  await page.getByRole("button", { name: "Telegram", exact: true }).click();
  await expect(page.getByText(/On a computer/)).toContainText("result.json");
  await expect(page.getByText(/phone-number link/)).toBeVisible();
  caption("Telegram Desktop exports the contacts list as result.json.");
  await page.waitForTimeout(1450);
  await page.getByRole("button", { name: "Try with a sample file" }).click();
  await expect(page.getByText("2 contacts found")).toBeVisible();
  await expect(page.getByText("1 ignored without a number", { exact: false })).toBeVisible();
  const contact = page.getByRole("checkbox", { name: /Juniper Vale.*Existing contact.*Add Telegram link/ });
  await expect(contact).toBeEnabled();
  await expect(page.locator(".signal-import").evaluate((element) => element.scrollWidth <= element.clientWidth)).resolves.toBe(true);
  caption("The review shows exclusions and offers to add a Telegram link to an existing contact.");
  await page.waitForTimeout(1450);
  await contact.focus();
  await page.keyboard.press("Space");
  await page.getByRole("button", { name: "Import selected (1)" }).click();
  await expect(page.getByRole("status")).toHaveText("1 contact imported.");
  caption("The selected update is confirmed.");
  await page.waitForTimeout(950);
  expect(errors).toEqual([]);
}
