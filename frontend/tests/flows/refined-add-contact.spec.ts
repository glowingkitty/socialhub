import { expect, test } from "../refined";
import type { Page } from "@playwright/test";
import { mockPlaces } from "../contact-helpers";

// "Add a contact" leads to Scan on "Share my profile": the old scan page is gone from the refined design.
const share = (page: Page) => page.locator(".share-look");
const scanning = async (page: Page) => {
  await expect(share(page)).toHaveAttribute("data-view", "scan");
  await expect(page).toHaveURL(/panel=share#people$/);
  await expect(page.locator(".add-contact-sheet, .add-page")).toHaveCount(0);
};

test("the old address opens Scan; closing returns to People", async ({ page }) => {
  await page.goto("/?design=refined#add_contact");
  await scanning(page);
  if (process.env.SHOT) { await page.waitForTimeout(600); await page.screenshot({ path: `test-results/x/${test.info().project.name}-scan.png`, scale: "css" }); }
  await page.getByRole("button", { name: "My code", exact: true }).click();
  await expect(page.locator(".share-code img")).toBeVisible();
  await share(page).getByRole("button", { name: "Close share", exact: false }).click();
  await expect(share(page)).toHaveCount(0);
  await expect(page).toHaveURL(/#people$/);
  // Share itself still starts with the own code.
  await page.goto("/?design=refined&panel=share#people");
  await expect(share(page)).toHaveAttribute("data-view", "code");
});

test("by hand still opens the empty form", async ({ page }) => {
  await mockPlaces(page);
  await page.goto("/?design=refined#add_contact");
  await scanning(page);
  await page.getByRole("button", { name: "Add someone without scanning" }).click();
  await page.getByRole("button", { name: "By hand" }).click();
  await expect(page.getByRole("region", { name: "Enter a contact" })).toBeVisible();
  await expect(share(page)).toHaveCount(0);
});
