import { expect } from "@playwright/test";

export default async function (page, { caption, checkpoint }) {
  const card = page.locator("[data-component=ConnectAccountsCard]");
  await expect(card).toBeVisible();
  caption("Posts offers to connect social accounts when none are connected.");
  await checkpoint("card");
  await page.waitForTimeout(1800);
  await card.getByRole("button", { name: "Close" }).click();
  await expect(card).toHaveCount(0);
  caption("Closing it removes it.");
  await checkpoint("closed");
  await page.waitForTimeout(1200);
}
