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
  const pull = (to: number) => drag(page, [180, 200], Array.from({ length: (to - 200) / 10 }, (_, step) => [180, 210 + step * 10]));
  await pull(240);
  await expect(panel(page)).toHaveCount(0);
  await pull(560);
  await expect(panel(page).getByTestId("people-location-confirm")).toBeInViewport();
  await page.keyboard.press("Escape");
  await expect(panel(page)).toHaveCount(0);
});

/** Finger moves in order; answers which moves the page kept for itself (Safari then neither scrolls nor reloads). */
const drag = (page: Page, from: [number, number], moves: [number, number][], onEach?: string) => page.evaluate(({ from, moves, onEach }) => {
  const list = document.querySelector(".people-list")!;
  // Playwright's WebKit has no Touch constructor: a plain event with the same fields.
  const touch = (type: string, at: [number, number] | null) => {
    const fingers = at ? [{ identifier: 1, target: list, clientX: at[0], clientY: at[1] }] : [];
    return list.dispatchEvent(Object.assign(new Event(type, { bubbles: true, cancelable: true }), { touches: fingers, targetTouches: fingers, changedTouches: fingers }));
  };
  touch("touchstart", from);
  const kept = moves.map((at) => { if (onEach === "scroll") scrollTo({ top: Math.max(0, scrollY - 80), behavior: "instant" }); return !touch("touchmove", at); });
  touch("touchend", null);
  return kept;
}, { from, moves, onEach });

test("pulling is the page's own touch from its first move, so Safari doesn't reload instead", async ({ page }) => {
  await open(page);
  expect(await page.evaluate(() => getComputedStyle(document.documentElement).overscrollBehaviorY)).toBe("none");
  expect(await drag(page, [180, 300], [[181, 312], [182, 380], [183, 470]])).toEqual([true, true, true]);
  await expect(panel(page).getByTestId("people-location-confirm")).toBeInViewport();
  await page.keyboard.press("Escape");
  await expect(panel(page)).toHaveCount(0);
  // Scrolling the list and moving sideways stay the browser's.
  expect(await drag(page, [180, 500], [[180, 480], [180, 300]])).toEqual([false, false]);
  expect(await drag(page, [180, 300], [[220, 310], [320, 480]])).toEqual([false, false]);
  await expect(panel(page)).toHaveCount(0);
});

test("a pull that starts further down opens the map once the list is at its top", async ({ page }) => {
  await open(page);
  await page.evaluate(() => scrollTo({ top: 200, behavior: "instant" }));
  await expect.poll(() => page.evaluate(() => scrollY)).toBe(200);
  await drag(page, [180, 200], [[180, 280], [180, 360], [180, 440], [180, 520], [180, 600]], "scroll");
  await expect(panel(page).getByTestId("people-location-confirm")).toBeInViewport();
});

test("without a home city the map still opens, by pulling and by the button", async ({ page }) => {
  await open(page);
  await page.evaluate(async () => {
    const { demo } = await import("/src/lib/demo.ts" as string);
    Object.assign(demo.me, { homeCity: "", privateHomeCity: undefined, currentCity: null });
  });
  await expect(line(page)).toHaveText("City or area");
  await drag(page, [180, 200], [[180, 215], [180, 400]]);
  await expect(panel(page).getByRole("heading")).toHaveText("Where people you've met see you");
  await expect(panel(page).getByTestId("people-location-confirm")).toBeDisabled();
  await panel(page).getByTestId("people-location-search").fill("Hamb");
  await panel(page).getByRole("button", { name: /^Hamburg/ }).click();
  await panel(page).getByTestId("people-location-confirm").click();
  await expect(line(page)).toHaveText("Shown around Hamburg");
});

test("a changed place moves Posts, Events and Spaces too, also after a reload", async ({ page }) => {
  await open(page);
  await line(page).click();
  await panel(page).getByTestId("people-location-search").fill("Hamb");
  await panel(page).getByRole("button", { name: /^Hamburg/ }).click();
  await panel(page).getByTestId("people-location-confirm").click();
  await expect(line(page)).toHaveText("Shown around Hamburg");
  const around = () => page.evaluate(async () => (await import("/src/lib/shown-around.ts" as string)).shownAround().city);
  expect(await around()).toBe("Hamburg");
  await page.evaluate(() => (globalThis as any).__shFlush());
  // No example space is in Hamburg: Potsdam is the nearest one from there (Berlin at home).
  for (const [section, nearest] of [["events", "hamburg"], ["communities", "potsdam"]]) {
    await page.goto(`/${section}?design=refined`);
    // As after signing in: the account starts without a current city.
    await page.evaluate(async () => { (await import("/src/lib/demo.ts" as string)).demo.me.currentCity = null; });
    const first = page.locator(".section-list > .section-group[data-group^='city:']").first();
    await expect(first).toHaveAttribute("data-group", `city:${nearest}`);
  }
  await page.goto("/posts?design=refined");
  await page.evaluate(async () => { (await import("/src/lib/demo.ts" as string)).demo.me.currentCity = null; });
  expect(await around()).toBe("Hamburg");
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
