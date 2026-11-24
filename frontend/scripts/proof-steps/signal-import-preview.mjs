import { expect } from "@playwright/test";

export default async function preview(page, { caption }) {
  await expect(page.getByText("2 contacts found")).toBeVisible();
  await expect(page.locator(".preview-toolbar")).toHaveCount(0);
  await expect(page.getByRole("checkbox", { name: /Iona Fable/ })).toBeDisabled();
  caption("The review shows the counts and marks contacts that are already added.");
  await page.waitForTimeout(950);
  await page.getByRole("searchbox").fill("12025550101");
  await page.getByRole("checkbox", { name: "Select all matches" }).check();
  await expect(page.getByRole("button", { name: "Import selected (1)" })).toBeEnabled();
  caption("Search by number and select the matching contact.");
  await page.waitForTimeout(1100);
}
