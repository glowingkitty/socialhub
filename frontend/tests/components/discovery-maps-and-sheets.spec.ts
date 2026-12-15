import { expect, test } from "@playwright/test";

test.beforeEach(async ({ page }) => {
  // Exercise the real map and marker layers without waiting on the public tile server.
  await page.route("https://tile.openstreetmap.org/**", route => route.abort());
});

test("co-located events open in chronological order while the map stays mounted", async ({ page }) => {
  await page.addInitScript(() => window.addEventListener("preview-map-select", event => {
    document.body.dataset.selectedPreviewItem = (event as CustomEvent<string>).detail;
  }));
  await page.goto("/dev/preview/CommunityMap?chrome=0&variant=stacked", { waitUntil: "domcontentloaded" });
  const cluster = page.getByRole("button", { name: "2 events", exact: true });
  await cluster.click();
  const sheet = page.getByRole("dialog", { name: "2 events" });
  await expect(sheet.locator("li")).toHaveText(["Morning repairFri, Jan 8 · 10:00", "Evening repairFri, Jan 8 · 18:00"]);
  await sheet.getByRole("button", { name: /Morning repair/ }).click();
  await expect(sheet).toBeHidden();
  await expect(page.locator("body")).toHaveAttribute("data-selected-preview-item", "morning");
  await expect(cluster).toBeVisible();

  for (let i = 0; i < 3; i++) {
    const zoom = page.getByRole("button", { name: "Zoom in", exact: true });
    if (await zoom.getAttribute("aria-disabled") === "true") break;
    await zoom.click({ timeout: 8000 });
  }
  await expect(page.locator(".community-stacked-pin")).toBeVisible();
  await cluster.click();
  await expect(sheet.locator("li")).toHaveCount(2);
});

test("a cluster zooms when its markers can separate", async ({ page }) => {
  await page.goto("/dev/preview/CommunityMap?chrome=0&variant=separable", { waitUntil: "domcontentloaded" });
  await page.getByRole("button", { name: "2 events here. Zoom in", exact: true }).click();
  await expect(page.getByRole("button", { name: "View Morning repair on events map" })).toBeVisible();
  await expect(page.getByRole("button", { name: "View Evening repair on events map" })).toBeVisible();
  await expect(page.getByRole("dialog", { name: "2 events" })).toHaveCount(0);
});

test("co-located spaces and people open the same map list", async ({ page }) => {
  for (const [url, marker, heading, entries] of [
    ["/dev/preview/CommunityMap?chrome=0&variant=stackedSpaces", "2 spaces", "2 spaces", ["Makers studio", "Repair studio"]],
    ["/dev/preview/PeopleMap?chrome=0&variant=stacked", "2 people here. View people", "View people", ["Ada", "Robin"]],
  ] as const) {
    await page.goto(url, { waitUntil: "domcontentloaded" });
    await page.getByRole("button", { name: marker, exact: true }).click();
    const sheet = page.getByRole("dialog", { name: heading, exact: true });
    for (const entry of entries) await expect(sheet.getByRole("button", { name: new RegExp(entry) })).toBeVisible();
    await sheet.getByRole("button", { name: "Close", exact: true }).click();
    await expect(sheet).toBeHidden();
  }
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
