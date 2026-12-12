import { expect, test } from "@playwright/test";
import { healthy } from "../helpers";

test("Public and Private interest selections are independent and can be copied", async ({ page }) => {
  await page.goto("/dev/preview/PeopleFilterSetup?chrome=0");
  const setup = page.getByRole("dialog", { name: "Interests" });
  await expect(setup).toBeVisible();
  await expect(page.locator(".preview-toolbar")).toHaveCount(0);
  await healthy(page);
  await expect(setup.getByRole("button", { name: "Public", exact: true })).toHaveAttribute("aria-pressed", "true");
  const search = setup.getByRole("searchbox", { name: "Search interests" });
  await search.fill("LGBTQ+");
  await setup.getByRole("button", { name: "LGBTQ+", exact: true }).click();
  await setup.getByRole("button", { name: "Private", exact: true }).click();
  await expect(setup.getByRole("button", { name: "Remove LGBTQ+", exact: true })).toHaveCount(0);
  await setup.getByRole("button", { name: "Copy from public" }).click();
  await expect(setup.getByRole("button", { name: "Remove Climbing", exact: true })).toBeVisible();
  await setup.getByRole("button", { name: "Remove LGBTQ+", exact: true }).click();
  await setup.getByRole("button", { name: "Public", exact: true }).click();
  await expect(setup.getByRole("button", { name: "Remove LGBTQ+", exact: true })).toBeVisible();
});
