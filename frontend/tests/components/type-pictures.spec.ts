import { expect, test } from "@playwright/test";
import { openRefined } from "../refined";

test("an item without a picture shows the drawing for its type", async ({ page }) => {
  for (const variant of ["", "food", "outdoors", "music", "games", "tech", "learning", "community"]) {
    await openRefined(page, "TypePicture", variant);
    const picture = page.locator("[data-component='TypePicture']");
    await expect(picture).toHaveAttribute("alt", "");
    await expect.poll(() => picture.evaluate((image: HTMLImageElement) => image.naturalWidth)).toBe(640);
    await page.screenshot({ path: `test-results/type-pictures/${variant || "crafts"}-${test.info().project.name}.png` });
  }
});
