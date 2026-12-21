import { expect, test } from "@playwright/test";
import { healthy } from "../helpers";

test("the Space entry preselects the Space and keeps Open join as the default", async ({ page }) => {
  await page.goto("/dev/preview/CommunityCreateSheet?variant=fromSpace&chrome=0");
  const sheet = page.getByRole("dialog", { name: "New community" });
  await expect(sheet).toBeVisible();
  await healthy(page);
  await expect(page.locator(".preview-toolbar")).toHaveCount(0);
  const open = sheet.getByRole("radio", { name: "Open join" });
  await expect(open).toBeChecked();
  const placement = await open.evaluate(input => {
    const control = input.getBoundingClientRect();
    const label = input.parentElement!.getBoundingClientRect();
    return { width: control.width, offset: control.left - label.left };
  });
  expect(placement.width).toBeLessThan(24);
  expect(placement.offset).toBeLessThan(12);
  const workshop = sheet.getByRole("button", { name: "Neighbourhood Workshop" });
  await expect(workshop).toHaveAttribute("aria-pressed", "true");
  await expect(sheet.getByRole("button", { name: "Create community" })).toBeDisabled();
  await sheet.getByLabel("Community name").fill("Repair Club");
  await sheet.getByRole("radio", { name: "Requires approval" }).check();
  const search = sheet.getByRole("searchbox", { name: "Search Spaces" });
  const studio = sheet.getByRole("button", { name: "Riverside Studio" });
  await search.fill("riverside");
  await expect(workshop).toHaveCount(0);
  await studio.click();
  await expect(studio).toHaveAttribute("aria-pressed", "true");
  await search.clear();
  await expect(workshop).toHaveAttribute("aria-pressed", "true");
  await expect(studio).toHaveAttribute("aria-pressed", "true");
  await expect(sheet.getByRole("button", { name: "Create community" })).toBeEnabled();
  await expect(sheet).toHaveCSS("position", "fixed");
});
