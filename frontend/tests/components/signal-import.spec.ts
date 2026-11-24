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
