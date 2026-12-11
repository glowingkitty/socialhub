import { expect } from "@playwright/test";

export default async function telegramImport(page, { caption }) {
  const errors = [];
  page.on("pageerror", (error) => errors.push(error));
  await page.locator(".add-fab").click();
  await page.getByRole("menuitem", { name: "Import contacts", exact: true }).click();
  await expect(page.getByRole("heading", { name: "Import contacts" })).toBeVisible();
  await expect(page.getByRole("navigation", { name: "Main navigation" })).toBeHidden();
  caption("Add contact opens the shared source picker.");
  await page.waitForTimeout(1100);
  await page.getByRole("button", { name: "Signal", exact: true }).click();
  await page.waitForLoadState("networkidle");

  const requests = [];
  const context = page.context();
  const record = (request) => { if (/^https?:/.test(request.url())) requests.push(request.url()); };
  context.on("request", record);
  await context.setOffline(true);
  const sample = page.getByRole("button", { name: "Try with a sample file" });
  await sample.click();
  await page.getByRole("checkbox", { name: /Juniper Vale/ }).check();
  await page.getByRole("button", { name: "Import selected (1)" }).click();
  await expect(page.getByRole("status")).toHaveText("1 contact added.");
  caption("Save a synthetic Signal contact while the browser is offline.");
  await page.waitForTimeout(1150);

  await page.getByRole("button", { name: "Change source" }).click();
  await page.getByRole("button", { name: "Telegram", exact: true }).click();
  await expect(page.getByText(/On a computer/)).toContainText("result.json");
  caption("Telegram Desktop can export only the contacts list as JSON.");
  await page.waitForTimeout(1450);
  await sample.click();
  await expect(page.getByText("2 people with a number · 1 ignored without a number · 1 invalid number")).toBeVisible();
  const juniper = page.getByRole("checkbox", { name: /Juniper Vale.*Existing contact.*Add Telegram link/ });
  await expect(juniper).toBeEnabled();
  caption("One number is missing and one is invalid. The Signal contact is eligible for a Telegram link.");
  await page.waitForTimeout(1650);

  await page.getByRole("checkbox", { name: "Select all", exact: true }).check();
  await page.getByRole("button", { name: "Import selected (2)" }).click();
  await expect(page.getByRole("status")).toHaveText("2 contacts imported.");
  const stored = await page.evaluate(() => JSON.parse(localStorage.getItem("socialhub-ui-demo-v1")).contacts);
  expect(stored).toHaveLength(2);
  expect(stored.find((contact) => contact.name === "Juniper Vale").accounts.map((link) => link.platform)).toEqual([
    "signal", "signal", "telegram", "telegram",
  ]);
  expect(stored.find((contact) => contact.name.includes("Élodie")).accounts[0].href).toBe("https://t.me/+12025550106");
  caption("The import adds links to the Signal contact and saves the new contact.");
  await page.waitForTimeout(1350);

  await page.getByRole("button", { name: "Change source" }).click();
  await page.getByRole("button", { name: "Telegram", exact: true }).click();
  await sample.click();
  await expect(page.getByText("0 new · 0 existing to update · 2 already added", { exact: true })).toBeVisible();
  await expect(page.getByRole("checkbox", { name: /Juniper Vale.*Already added/ })).toBeDisabled();
  expect(requests).toEqual([]);
  expect(errors).toEqual([]);
  caption("Both entries are already added. The browser made zero HTTP requests during import.");
  await page.waitForTimeout(1500);
  context.off("request", record);
  await context.setOffline(false);
}
