import { expect, test } from "@playwright/test";

test("the bottom sheet is viewport-aligned and blurs its backdrop", async ({ page }) => {
  await page.goto("/dev/preview/BottomSheet?chrome=0");
  const sheet = page.getByRole("dialog", { name: "Add contact" });
  await expect(sheet).toContainText("Scan a QR code");
  await expect.poll(() => sheet.evaluate((element) => getComputedStyle(element, "::backdrop").backdropFilter)).toContain("blur(");
  await expect.poll(() => sheet.evaluate((element) => Math.abs(innerHeight - element.getBoundingClientRect().bottom))).toBeLessThan(1);
});

test("action menus render one real icon per row and blur the app", async ({ page }) => {
  await page.goto("/dev/preview/ActionsMenu?chrome=0");
  const surface = page.getByRole("dialog", { name: "Post options" });
  await expect(surface).toBeVisible();
  await expect(surface.getByRole("menuitem", { name: "Edit post" }).locator('svg[data-action-icon="edit"] path')).toHaveCount(1);
  await expect(surface.getByRole("menuitem", { name: "Delete post" }).locator('svg[data-action-icon="delete"] path')).toHaveCount(1);
  await expect.poll(() => surface.evaluate((element) => getComputedStyle(element).backdropFilter)).toContain("blur(");
});
