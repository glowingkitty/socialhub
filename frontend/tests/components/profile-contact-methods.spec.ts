import { expect, test } from "@playwright/test";

test("the contact methods preview exposes Signal for copying and Telegram for opening", async ({ page }) => {
  await page.addInitScript(() => {
    Object.defineProperty(navigator.clipboard, "writeText", {
      value: async (value: string) => { document.documentElement.dataset.lastCopied = value; },
    });
  });
  await page.goto("/dev/preview/PrivateMessengers?chrome=0");
  const methods = page.getByRole("region", { name: "Ways to reach Robin" });
  await expect(methods.getByRole("heading")).toHaveText("Ways to reach Robin");
  await expect(methods.getByText("robin.42", { exact: true })).toBeVisible();
  await expect(methods.getByRole("link", { name: "Open Telegram @robin_example" })).toHaveAttribute("href", "https://t.me/robin_example");
  await methods.getByRole("button", { name: "Copy Signal username robin.42" }).click();
  await expect(page.locator("html")).toHaveAttribute("data-last-copied", "robin.42");
  await expect(methods.locator("[data-private]")).toHaveCount(0);
});
