import { expect, test, type Page } from "@playwright/test";

// People in the refined design: the list, "Where are you" (R2WhereB, R2Pull) and the search.
const feature = (name: string, properties: Record<string, string>, coordinates: [number, number]) =>
  ({ type: "Feature", geometry: { type: "Point", coordinates }, properties: { name, ...properties } });
async function open(page: Page) {
  await page.route("https://tile.openstreetmap.org/**", (route) => route.fulfill({ status: 204 }));
  await page.route("https://photon.komoot.io/**", (route) => route.fulfill({ json: { features: route.request().url().includes("/reverse")
    ? [feature("Altona", { osm_key: "place", osm_value: "suburb", city: "Hamburg", district: "Altona", country: "Germany" }, [9.93, 53.55])]
    : [feature("Hamburg", { osm_key: "place", osm_value: "city", country: "Germany" }, [9.9937, 53.5511])] } }));
  await page.setViewportSize({ width: 390, height: 844 });
  await page.goto("/people?design=refined");
  await expect(page.getByTestId("people-location-line")).toHaveText("Shown around Berlin");
}
const line = (page: Page) => page.getByTestId("people-location-line");
const panel = (page: Page) => page.getByTestId("people-location-panel");

test("where are you: a chosen city is a draft until Show me here", async ({ page }) => {
  await open(page);
  await line(page).click();
  await expect(panel(page).getByTestId("map-area")).toBeVisible();
  await panel(page).getByTestId("people-location-search").fill("Hamb");
  await panel(page).getByRole("button", { name: /^Hamburg/ }).click();
  await expect(panel(page).getByRole("heading")).toContainText("Hamburg");
  await expect(line(page)).toHaveText("Shown around Berlin");
  await panel(page).getByTestId("people-location-done").click();
  await expect(panel(page)).toHaveCount(0);
  await expect(line(page)).toHaveText("Shown around Berlin");

  await line(page).click();
  await panel(page).getByTestId("people-location-search").fill("Hamb");
  await panel(page).getByRole("button", { name: /^Hamburg/ }).click();
  await panel(page).getByTestId("people-location-confirm").click();
  await expect(panel(page)).toHaveCount(0);
  await expect(line(page)).toHaveText("Shown around Hamburg");

  await line(page).click();
  await panel(page).getByTestId("people-location-home").click();
  await panel(page).getByTestId("people-location-confirm").click();
  await expect(line(page)).toHaveText("Shown around Berlin");
});

test("where are you: the device's place is only shown after Show me here", async ({ page, context }) => {
  await context.grantPermissions(["geolocation"]);
  await context.setGeolocation({ latitude: 53.55, longitude: 9.93 });
  await open(page);
  await line(page).click();
  await panel(page).getByTestId("people-location-device").click();
  await expect(panel(page).getByRole("heading")).toContainText("Hamburg");
  await expect(line(page)).toHaveText("Shown around Berlin");
  await panel(page).getByTestId("people-location-confirm").click();
  await expect(line(page)).toContainText("Hamburg");
});

test("pulling the list brings the map down, a short pull lets go", async ({ page }) => {
  await open(page);
  const pull = (to: number) => page.evaluate((to) => {
    const touch = (type: string, y: number | null) => document.querySelector(".people-location")!.dispatchEvent(new TouchEvent(type, { bubbles: true, cancelable: true,
      touches: y === null ? [] : [new Touch({ identifier: 1, target: document.body, clientX: 180, clientY: y })] }));
    touch("touchstart", 200);
    for (let y = 210; y <= to; y += 10) touch("touchmove", y);
    touch("touchend", null);
  }, to);
  await pull(240);
  await expect(panel(page)).toHaveCount(0);
  await pull(560);
  await expect(panel(page).getByTestId("people-location-confirm")).toBeInViewport();
  await page.keyboard.press("Escape");
  await expect(panel(page)).toHaveCount(0);
});

test("search: results under their own heading, kept over a reload, closing brings the list back", async ({ page }) => {
  await open(page);
  await page.getByRole("button", { name: "Search this section" }).first().click();
  const field = page.getByRole("searchbox", { name: "Search people" });
  await expect(field).toBeFocused();
  await field.fill("Lena");
  await expect(page.getByRole("heading", { name: "“Lena”" })).toBeVisible();
  await expect(page.locator('[data-person-id="lena"]').first()).toBeVisible();
  await expect(page.getByRole("region", { name: "Requests" })).toHaveCount(0);
  await expect(page.locator(".nav-position")).not.toBeVisible();
  // Kept over a reload: the row is closed, the heading and the magnifier say what is searched.
  await page.reload();
  await expect(page.getByRole("heading", { name: "“Lena”" })).toBeVisible();
  await expect(field).toHaveCount(0);
  await page.getByRole("button", { name: "Search this section" }).first().click();
  await expect(field).toHaveValue("Lena");
  await page.getByRole("button", { name: "Close search" }).click();
  await expect(field).toHaveCount(0);
  await expect(line(page)).toBeVisible();
});

test("filters: chosen in the sheet, the list follows, and they are remembered", async ({ page }) => {
  await open(page);
  await page.getByRole("button", { name: "Search and filter" }).click();
  const sheet = page.getByRole("dialog", { name: "Filter people" });
  await sheet.getByRole("radio", { name: "Close friends" }).check();
  await sheet.getByRole("button", { name: /^Sort/ }).click();
  await sheet.getByRole("radio", { name: /Name/ }).check({ force: true });
  await sheet.getByRole("button", { name: "Done" }).click();
  await sheet.getByRole("button", { name: /^Show \d+ (people|person)$/ }).click();
  await expect(sheet).not.toBeVisible();
  await page.reload();
  await page.getByRole("button", { name: "Search and filter" }).click();
  await expect(sheet.getByRole("radio", { name: "Close friends" })).toBeChecked();
});
