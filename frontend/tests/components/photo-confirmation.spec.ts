import { expect, test } from "@playwright/test";

test("the private question says it is routine, offers three answers and disappears after one", async ({ page }) => {
  await page.goto("/dev/preview/PhotoConfirmation?chrome=0");
  await expect(page.getByText("Just a routine check, nothing's wrong.", { exact: false })).toBeVisible();
  await expect(page.getByText("It doesn't mean anyone was reported", { exact: false })).toBeVisible();
  await expect(page.getByRole("button", { name: "No", exact: true })).toBeVisible();
  await expect(page.getByRole("button", { name: "Not sure", exact: true })).toBeVisible();
  await page.getByRole("button", { name: "Yes, looks like them", exact: true }).click();
  await expect(page.getByText("Just a routine check", { exact: false })).toHaveCount(0);
});

test("the owner sees the photo status and can update it", async ({ page }) => {
  await page.goto("/dev/preview/PhotoConfirmation?chrome=0&variant=owner-not-confirmed");
  await expect(page.getByText("Photo not confirmed", { exact: true })).toBeVisible();
  await expect(page.getByRole("button", { name: "Update photo" })).toBeVisible();
  await expect(page.getByText("On-device check unverified", { exact: true })).toBeVisible();
  await expect(page.getByRole("button", { name: "No", exact: true })).toHaveCount(0);
});
