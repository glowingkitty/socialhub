import { expect, test } from "@playwright/test";

test.beforeEach(async ({ page }) => {
  // Exercise the real map and marker layers without waiting on the public tile server.
  await page.route("https://tile.openstreetmap.org/**", route => route.abort());
});

test("the counted pin still selects all members at maximum zoom", async ({ page }) => {
  await page.addInitScript(() => window.addEventListener("preview-map-cluster", event => {
    document.body.dataset.clusterMembers = (event as CustomEvent<string[]>).detail.sort().join(",");
  }));
  await page.goto("/dev/preview/CommunityMap?chrome=0&variant=stacked", { waitUntil: "domcontentloaded" });
  for (let i = 0; i < 3; i++) await page.getByRole("button", { name: "Zoom in", exact: true }).click();
  await expect(page.locator(".community-stacked-pin")).toBeVisible();
  await page.getByRole("button", { name: "2 events", exact: true }).click();
  await expect(page.locator("body")).toHaveAttribute("data-cluster-members", "evening,morning");
  await expect(page.getByRole("dialog")).toHaveCount(0);
});

test("a cluster zooms when its markers can separate", async ({ page }) => {
  await page.goto("/dev/preview/CommunityMap?chrome=0&variant=separable", { waitUntil: "domcontentloaded" });
  await page.getByRole("button", { name: "2 events here. Zoom in", exact: true }).click();
  await expect(page.getByRole("button", { name: "View Morning repair on events map" })).toBeVisible();
  await expect(page.getByRole("button", { name: "View Evening repair on events map" })).toBeVisible();
  await expect(page.getByRole("dialog", { name: "2 events" })).toHaveCount(0);
});

test("community form can scroll, find a space beyond suggestions and dismiss from the handle", async ({ page }) => {
  await page.goto("/dev/preview/CommunityCreateSheet?chrome=0&variant=long");
  const sheet = page.getByRole("dialog", { name: "New community" });
  await expect(sheet.getByRole("heading")).toBeVisible();
  await sheet.getByRole("textbox", { name: "Community name" }).fill("Repair community");
  const search = sheet.getByRole("searchbox");
  await search.fill("repair studio 30");
  const option = sheet.getByRole("button", { name: "Repair Studio 30" });
  await option.click();
  await expect(option).toHaveAttribute("aria-pressed", "true");
  await search.clear();
  await expect(option).toBeVisible();
  const handle = (await sheet.locator(".bottom-sheet-handle").boundingBox())!;
  await page.mouse.move(handle.x + handle.width / 2, handle.y + 8);
  await page.mouse.down();
  await page.mouse.move(handle.x + handle.width / 2, handle.y + 90, { steps: 4 });
  await page.mouse.up();
  await expect(sheet).toBeHidden();
});
