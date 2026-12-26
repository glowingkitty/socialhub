import * as fixtures from "../../src/lib/fixtures";
import { expect, test } from "../refined";

const SVG = '<svg xmlns="http://www.w3.org/2000/svg" width="40" height="30"><rect width="40" height="30" fill="#24707a"/></svg>';

for (const [name, width, height] of [["phone", 390, 664], ["tall phone", 390, 844], ["iPad", 820, 1180], ["laptop", 1440, 900]] as const)
  test(`${name}: the count on a space's pictures, and a picture beside it, lead to the pictures`, async ({ page }) => {
    await page.setViewportSize({ width, height });
    const seed = structuredClone({ ...fixtures, schemaVersion: 5 });
    const photo = (id: string) => ({ id, space_id: "xhain", source_url: "https://example.org/photo", author: "Ada", licence: "CC BY 4.0", attribution: "Ada · CC BY 4.0" });
    Object.assign(seed.spaces.find(({ id }) => id === "xhain")!, { photos: ["one", "two", "three", "four"].map(photo) });
    await page.addInitScript((data) => localStorage.setItem("socialhub-ui-demo-v1", JSON.stringify(data)), seed);
    await page.route(/space-photos|catalog-photos|\/photos\//, (route) => route.fulfill({ contentType: "image/svg+xml", body: SVG }));
    for (const from of ["count", "picture"]) {
      await page.goto("/#people");
      await page.goto("/?panel=space:xhain#spaces");
      const pane = page.locator("#context-pane");
      const pictures = pane.getByRole("tab", { name: "Pictures", exact: true });
      await expect(pictures).toHaveAttribute("aria-selected", "false");
      const bar = pane.locator(".profile-sections-bar");
      const before = (await bar.boundingBox())!.y;
      if (from === "count") await pane.getByRole("button", { name: "4 photos" }).click();
      else await pane.locator(".opened-pictures .picture-mosaic button").first().click();
      await expect(pictures).toHaveAttribute("aria-selected", "true");
      await expect(pictures).toBeFocused();
      // The section stands below the floating bar, or as far up as the page goes.
      await expect.poll(async () => {
        const end = await pane.evaluate((node) => { const scroller = node.scrollHeight > node.clientHeight + 1 ? node : document.scrollingElement!; return scroller.scrollHeight - scroller.clientHeight - scroller.scrollTop < 2; });
        const y = (await bar.boundingBox())!.y;
        return y < before && y >= 60 && (y < 110 || end);
      }).toBe(true);
      await expect(pane.locator(".opened-section .picture-mosaic img").first()).toBeInViewport();
      await expect(page.locator(".app-shell")).not.toHaveAttribute("data-chrome-hidden");
      if (process.env.SHOTS) await page.screenshot({ path: `${process.env.SHOTS}/count-${test.info().project.name}-${name}-${from}.png` });
    }
  });
