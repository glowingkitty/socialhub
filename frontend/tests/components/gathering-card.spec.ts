import { expect, test } from "@playwright/test";
import { preview } from "../helpers";

test("a gathering card uses one image and remains a keyboard-accessible button", async ({ page }) => {
  const tile = '<svg xmlns="http://www.w3.org/2000/svg" width="256" height="256"><rect width="256" height="256" fill="#dce8d9"/></svg>';
  await page.route("**/public/map-images/**", (route) =>
    route.fulfill({ contentType: "image/svg+xml", body: tile }));
  await preview(page, "GatheringCard", "community");
  const button = page.getByRole("button", { name: /^View / });
  const card = page.locator(".gathering-slot");
  const picture = card.locator(".image-wrap, .item-card-picture");
  const image = card.getByRole("img", { name: "Map of the location" });
  await expect(image).toHaveAttribute("src", /\/public\/map-images\/event\/[^/?]+$/);
  await expect.poll(() => image.evaluate((img: HTMLImageElement) => img.naturalWidth)).toBe(256);
  await expect(picture.locator("img")).toHaveCount(1);
  await expect(card.locator(".map-preview, .leaflet-container")).toHaveCount(0);
  await expect(card.getByText("© OpenStreetMap")).toBeVisible();
  await page.evaluate(() => window.addEventListener("preview-open", () => document.body.dataset.opened = "true"));
  await button.focus();
  await page.keyboard.press("Enter");
  await expect(page.locator("body")).toHaveAttribute("data-opened", "true");
  await page.screenshot({ path: `test-results/gathering-card/map-${test.info().project.name}.png` });
  await preview(page, "GatheringCard");
  await expect(picture.locator("img")).toHaveCount(1);
  await expect(image).toHaveCount(0);
});

// Owner report (iPad, TestFlight 13): the square map tile left a dark band beside it. It fills
// the picture at every card width and is clipped to it (Apple CatalogMapImage scaledToFill).
for (const [width, height] of [[390, 844], [820, 1180], [1180, 820], [1440, 900]]) {
  test(`the map picture fills the card's picture at ${width}px`, async ({ page }, info) => {
    test.skip(info.project.name !== "laptop", "The size is set explicitly.");
    const tile = '<svg xmlns="http://www.w3.org/2000/svg" width="256" height="256"><rect width="256" height="256" fill="#dce8d9"/></svg>';
    await page.route("**/public/map-images/**", (route) => route.fulfill({ contentType: "image/svg+xml", body: tile }));
    await page.setViewportSize({ width, height });
    await preview(page, "GatheringCard", "community");
    const wrap = page.locator(".image-wrap").first();
    const image = wrap.getByRole("img", { name: "Map of the location" });
    await expect.poll(() => image.evaluate((img: HTMLImageElement) => img.naturalWidth)).toBe(256);
    await expect(image).toHaveCSS("object-fit", "cover");
    const [box, picture] = await Promise.all([wrap.boundingBox(), image.boundingBox()]);
    // Wider than tall at every width but the phone: "contain" would leave bands left and right.
    expect(picture!.x).toBeCloseTo(box!.x, 0);
    expect(picture!.y).toBeCloseTo(box!.y, 0);
    expect(picture!.width).toBeCloseTo(box!.width, 0);
    expect(picture!.height).toBeCloseTo(box!.height, 0);
    await page.screenshot({ path: `test-results/gathering-card/map-fill-${width}.png` });
  });
}
