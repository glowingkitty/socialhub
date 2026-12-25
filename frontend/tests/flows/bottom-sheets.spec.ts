/** Every surface from the bottom is the same sheet. Native: BottomSheetUITests.swift. */
import { expect, test, type Locator, type Page } from "@playwright/test";
import { expectBackdrop, inNewLook } from "../refined";

async function checkSheet(page: Page, sheet: Locator) {
  await expect(sheet).toBeVisible();
  const viewport = page.viewportSize()!;
  // Attached to the bottom edge, never taller than the screen. From iPad on the refined filter is a
  // card above its button (`PadFiltPeople`): 420 wide, 92 above the edge.
  const gap = await inNewLook(page) && viewport.width >= 700 ? 92 : 0;
  await expect.poll(async () => Math.round(viewport.height - (await sheet.boundingBox())!.y - (await sheet.boundingBox())!.height)).toBe(gap);
  const box = (await sheet.boundingBox())!;
  expect(box.width).toBeLessThanOrEqual(Math.min(viewport.width, 560) + 1);
  expect(box.y).toBeGreaterThan(0);
  await expectBackdrop(sheet);
}

for (const [name, size] of [["phone", { width: 375, height: 667 }], ["large phone", { width: 430, height: 932 }], ["tablet", { width: 820, height: 1180 }]] as const) {
  test(`filters open as bottom sheets and the event search stays open (${name})`, async ({ page }) => {
    await page.setViewportSize(size);
    for (const [section, label] of [["posts", "Filter posts"], ["events", "Filter events"], ["chats", "Filter chats"]] as const) {
      await page.goto(`/#${section}`);
      await page.getByRole("button", { name: "Search and filter", exact: true }).click();
      const sheet = page.getByRole("dialog", { name: label, exact: true });
      await checkSheet(page, sheet);
      if (section === "events") {
        // The refined search has its own bar, which stays above the filters' button.
        const refined = await inNewLook(page);
        if (refined) {
          await sheet.getByRole("button", { name: "Close filters" }).click();
          await page.getByRole("button", { name: "Search this section", exact: true }).click();
        }
        const search = refined ? page.getByRole("searchbox", { name: "Search events" }) : sheet.getByRole("textbox", { name: "Search events" });
        await search.fill("craft");
        // A phone keyboard shrinks the viewport: the sheet and the field stay.
        await page.setViewportSize({ width: size.width, height: size.height - 300 });
        await expect(search).toBeFocused();
        await expect(search).toHaveValue("craft");
        await page.setViewportSize(size);
        if (refined) {
          // From there the filters open too, and what was searched stays.
          await page.getByRole("button", { name: "Search and filter", exact: true }).click();
          await expect(sheet).toBeVisible();
          await expect(search).toHaveValue("craft");
        }
      }
      await sheet.getByRole("button", { name: "Close filters" }).click();
      await expect(sheet).toBeHidden();
    }
  });
}
