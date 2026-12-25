import { expect, test } from "@playwright/test";
import { expectBackdrop, inNewLook } from "../refined";

test("the bottom sheet sits at the bottom and sets the app behind it back", async ({ page }) => {
  await page.goto("/dev/preview/BottomSheet?chrome=0");
  const sheet = page.getByRole("dialog", { name: "Add contact" });
  await expect(sheet).toContainText("Scan a QR code");
  await expectBackdrop(sheet);
  // From iPad on the refined sheet is a card that floats 24px above the edge.
  const gap = await inNewLook(page) && page.viewportSize()!.width >= 700 ? 24 : 0;
  await expect.poll(() => sheet.evaluate((element) => innerHeight - element.getBoundingClientRect().bottom)).toBeCloseTo(gap, 0);
});

test("action menus render one real icon per row and set the app back", async ({ page }) => {
  await page.goto("/dev/preview/ActionsMenu?chrome=0");
  const surface = page.getByRole("dialog", { name: "Post options" });
  await expect(surface).toBeVisible();
  const refined = await inNewLook(page);
  await expect(surface.getByRole("menuitem", { name: "Edit post" }).locator(refined ? 'svg[data-lucide="pencil"]:has(path)' : 'svg[data-action-icon="edit"]:has(path)')).toHaveCount(1);
  await expect(surface.getByRole("menuitem", { name: "Delete post" }).locator(refined ? 'svg[data-lucide="trash-2"]:has(path)' : 'svg[data-action-icon="delete"]:has(path)')).toHaveCount(1);
  // The menu's own layer covers the page: one scrim without blur (refined), or the earlier blur.
  const layer = () => surface.evaluate((element) => {
    const style = getComputedStyle(element);
    return { blur: style.backdropFilter, dim: style.backgroundColor, behind: getComputedStyle(element, "::backdrop").backgroundColor };
  });
  if (refined) await expect.poll(layer).toEqual({ blur: "none", dim: "rgba(8, 5, 3, 0.5)", behind: "rgba(0, 0, 0, 0)" });
  else await expect.poll(async () => (await layer()).blur).toContain("blur(");
});
