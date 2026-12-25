import { expect, test } from "@playwright/test";
import { openRefined } from "../refined";

test("a place without a photo shows a coloured map with its kind's icon", async ({ page }) => {
  for (const [variant, icon] of [["", "coffee"], ["station", "train-front"], ["point", "map-pin"]]) {
    await openRefined(page, "PlaceKindPicture", variant);
    const disc = page.locator("[data-component='PlaceKindPicture'] > span");
    expect(await disc.boundingBox()).toMatchObject({ width: 72, height: 72 });
    await expect(disc.locator(`[data-lucide='${icon}']`)).toHaveCount(1);
    await page.screenshot({ path: `test-results/place-pictures/${variant || "cafe"}-${test.info().project.name}.png` });
  }
  await openRefined(page, "PlaceKindPicture", "small");
  expect(await page.locator("[data-component='PlaceKindPicture'] > span").boundingBox()).toMatchObject({ width: 38, height: 38 });
});
