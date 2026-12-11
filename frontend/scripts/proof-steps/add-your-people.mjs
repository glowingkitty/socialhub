import { expect } from "@playwright/test";

export default async function (page, { checkpoint, caption }) {
  await page.getByRole("link", { name: "Add your people", exact: true }).click();
  await expect(page.locator(".contact-import").getByRole("heading", { name: "Add your people" })).toBeVisible();
  caption("Open Add your people from the People page.");
  await expect(page.getByRole("button", { name: "Telegram", exact: true })).toBeVisible();
  await page.waitForTimeout(425);
  await checkpoint("sources");

  await page.getByRole("button", { name: "Signal", exact: true }).click();
  await expect(page.getByRole("heading", { name: "Import from Signal" })).toBeVisible();
  caption("Choose Signal and open a synthetic export.");
  await page.getByRole("button", { name: "Try with a sample file" }).click();
  await expect(page.getByRole("heading", { name: "Review contacts" })).toBeVisible();
  await checkpoint("review");
  await page.getByRole("checkbox", { name: /Juniper Vale/ }).check();
  await page.getByRole("button", { name: "Import selected (1)" }).click();
  await expect(page.getByRole("status")).toHaveText("1 contact added.");
  caption("Save one contact from the review list.");

  await page.getByRole("button", { name: "Change source" }).click();
  await page.getByRole("button", { name: "Telegram", exact: true }).click();
  await page.getByRole("button", { name: "Try with a sample file" }).click();
  const match = page.getByRole("checkbox", { name: /Juniper Vale.*Existing contact/ });
  await expect(match).toBeVisible();
  caption("Telegram suggests adding its link to the same contact.");
  await checkpoint("match");
  await match.check();
  await page.getByRole("button", { name: "Import selected (1)" }).click();
  await expect(page.getByText("0 new contacts · Added Telegram to 1 existing contact.")).toBeVisible();
  caption("The existing record gets the selected link.");
}
