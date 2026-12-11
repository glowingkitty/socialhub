import { expect, test } from "@playwright/test";

test("the private question disappears after an answer", async ({ page }) => {
  await page.goto("/dev/preview/PhotoConfirmation?chrome=0");
  await expect(page.getByText("Does this photo look like them?")).toBeVisible();
  await expect(page.getByRole("button", { name: "No", exact: true })).toBeVisible();
  await page.getByRole("button", { name: "Yes", exact: true }).click();
  await expect(page.getByText("Does this photo look like them?")).toHaveCount(0);
});

test("the owner sees the photo status and can update it", async ({ page }) => {
  await page.goto("/dev/preview/PhotoConfirmation?chrome=0&variant=owner-not-confirmed");
  await expect(page.getByText("Photo not confirmed", { exact: true })).toBeVisible();
  await expect(page.getByRole("button", { name: "Update photo" })).toBeVisible();
  await expect(page.getByText("On-device check unverified", { exact: true })).toBeVisible();
  await expect(page.getByRole("button", { name: "No", exact: true })).toHaveCount(0);
});
