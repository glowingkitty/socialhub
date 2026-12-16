/** Every surface from the bottom is the same sheet. Native: BottomSheetUITests.swift. */
import { expect, test, type Locator, type Page } from "@playwright/test";

async function checkSheet(page: Page, sheet: Locator) {
  await expect(sheet).toBeVisible();
  const viewport = page.viewportSize()!;
  // Attached to the bottom edge, centred, never taller than the screen.
  await expect.poll(async () => Math.round(viewport.height - (await sheet.boundingBox())!.y - (await sheet.boundingBox())!.height)).toBe(0);
  const box = (await sheet.boundingBox())!;
  expect(box.width).toBeLessThanOrEqual(Math.min(viewport.width, 560) + 1);
  expect(box.y).toBeGreaterThan(0);
  expect(await sheet.evaluate((element) => getComputedStyle(element, "::backdrop").backdropFilter)).toContain("blur(");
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
        const search = sheet.getByRole("textbox", { name: "Search events" });
        await search.fill("craft");
        // A phone keyboard shrinks the viewport: the sheet and the field stay.
        await page.setViewportSize({ width: size.width, height: size.height - 300 });
        await expect(search).toBeFocused();
        await expect(search).toHaveValue("craft");
        await page.setViewportSize(size);
      }
      await sheet.getByRole("button", { name: "Close filters" }).click();
      await expect(sheet).toBeHidden();
    }
  });
}
