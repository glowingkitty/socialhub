import { expect, test } from "@playwright/test";
import { healthy } from "../helpers";

test("the Space entry preselects the Space and keeps Open join as the default", async ({ page }) => {
  await page.goto("/dev/preview/CommunityCreateSheet?variant=fromSpace&chrome=0");
  const sheet = page.getByRole("dialog", { name: "New community" });
  await expect(sheet).toBeVisible();
  await healthy(page);
  await expect(page.locator(".preview-toolbar")).toHaveCount(0);
  await expect(sheet.getByRole("radio", { name: "Open join" })).toBeChecked();
  await expect(sheet.getByRole("checkbox", { name: "Neighbourhood Workshop" })).toBeChecked();
  await expect(sheet.getByRole("button", { name: "Create community" })).toBeDisabled();
  await sheet.getByLabel("Community name").fill("Repair Club");
  await sheet.getByRole("radio", { name: "Requires approval" }).check();
  await sheet.getByRole("searchbox", { name: "Search Spaces" }).fill("riverside");
  await sheet.getByRole("checkbox", { name: "Riverside Studio" }).check();
  await expect(sheet.getByRole("checkbox", { name: "Neighbourhood Workshop" })).toBeChecked();
  await expect(sheet.getByRole("button", { name: "Create community" })).toBeEnabled();
  await expect(sheet).toHaveCSS("position", "fixed");
});
