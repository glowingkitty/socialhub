import { expect, test, type Page } from "@playwright/test";

/** Answers the map search with one place and records what was sent to it. */
async function mapSearch(page: Page) {
  const sent: string[] = [];
  await page.route(/photon/, async (route) => {
    const url = new URL(route.request().url());
    if (url.pathname.startsWith("/api")) sent.push(url.searchParams.get("q") ?? "");
    await route.fulfill({ json: { features: [{ geometry: { coordinates: [13.4, 52.5] }, properties: { name: "Kitchen Studio", city: "Berlin", osm_id: 1 } }] } });
  });
  await page.addInitScript(() => {
    (window as any).__picks = [];
    document.addEventListener("preview-action", (event) => (window as any).__picks.push((event as CustomEvent).detail));
  });
  return sent;
}
const picks = (page: Page) => page.evaluate(() => (window as any).__picks.filter((entry: any) => entry.action === "pick"));

test("a project takes free text, and typing alone sends nothing to the map search", async ({ page }) => {
  const sent = await mapSearch(page);
  await page.goto("/dev/preview/PlaceChooser?variant=project&chrome=0");
  const dialog = page.getByRole("dialog");
  await dialog.getByRole("searchbox").fill("kitchen");
  await expect(dialog.getByRole("button", { name: "Use “kitchen”" })).toBeVisible();
  await page.waitForTimeout(600); // nothing happens: twice the search delay
  expect(sent).toEqual([]);
  await dialog.getByRole("button", { name: "Search the map for “kitchen”" }).click();
  await expect(dialog.getByRole("button", { name: /Kitchen Studio/ })).toBeVisible();
  expect(sent).toEqual(["kitchen"]);
  // New words wait for a tap again.
  await dialog.getByRole("searchbox").fill("my kitchen");
  await expect(dialog.getByRole("button", { name: "Search the map for “my kitchen”" })).toBeVisible();
  await dialog.getByRole("searchbox").press("Enter");
  await expect.poll(() => picks(page)).toEqual([{ action: "pick", choice: { kind: "place", place: { name: "my kitchen", source: "typed" } } }]);
  expect(sent).toEqual(["kitchen"]);
});

test("Enter prefers a real match over the typed words", async ({ page }) => {
  await mapSearch(page);
  await page.goto("/dev/preview/PlaceChooser?variant=project&chrome=0");
  const search = page.getByRole("dialog").getByRole("searchbox");
  await search.fill("motionlab");
  await search.press("Enter");
  await expect.poll(async () => (await picks(page))[0]?.choice.kind).toMatch(/event|space/);
});

test("a post searches the map while typing and offers no free text", async ({ page }) => {
  const sent = await mapSearch(page);
  await page.goto("/dev/preview/PlaceChooser?variant=noPosition&chrome=0");
  const dialog = page.getByRole("dialog");
  await dialog.getByRole("searchbox").fill("kitchen");
  await expect(dialog.getByRole("button", { name: /Kitchen Studio/ })).toBeVisible();
  expect(sent).toEqual(["kitchen"]);
  await expect(dialog.getByRole("button", { name: /^Use “/ })).toHaveCount(0);
  await expect(dialog.getByRole("button", { name: /^Search the map/ })).toHaveCount(0);
});
