import { expect, test } from "../refined";
import type { Page } from "@playwright/test";

// "You met here …" on a profile and at the start of a chat: the card opens the place, the pencil
// changes it. Also in WebKit (project iphone-webkit), where the owner found it.
test.beforeEach(async ({ page }) => {
  await page.route(/tile\.openstreetmap\.org/, (route) => route.abort());
  await page.route(/photon\.komoot\.io/, (route) => route.fulfill({ json: { features: [{
    geometry: { coordinates: [13.4262, 52.4968] }, properties: { name: LONG, city: "Berlin", country: "Germany", osm_key: "amenity", osm_value: "cafe" },
  }] } }));
});
const LONG = "Stehcafé am alten Güterbahnhof hinter dem Nachbarschaftstreff";
const card = (page: Page) => page.locator(".met-card:visible");
const change = (page: Page) => card(page).getByRole("button", { name: "Change where you met" });

for (const [where, url, home] of [
  ["a profile", "/people?panel=profile:lena", ".profile-header"],
  ["a chat", "/chats?panel=chat%3Alena", ".chat-start"],
] as const) {
  test(`${where}: the card opens the space page and Back returns; the pencil edits`, async ({ page }) => {
    await page.goto(url);
    await card(page).getByRole("button", { name: /You met here.*Neighbourhood Garden Open space page/ }).click();
    await expect(page).toHaveURL(/panel=space(:|%3A)garden/);
    await expect(page.getByRole("heading", { name: "Neighbourhood Garden" }).first()).toBeVisible();
    await expect(page.locator(".met-sheet")).toHaveCount(0);
    await page.goBack();
    await expect(page.locator(home)).toBeVisible();

    await change(page).focus();
    await page.keyboard.press("Enter");
    await expect(page.locator(".met-sheet")).toBeVisible();
    await expect(page).not.toHaveURL(/panel=space/);
  });

  test(`${where}: a place without a page opens in Maps`, async ({ page }) => {
    await page.goto(url);
    await change(page).click();
    await page.getByRole("button", { name: "Search a place or event" }).click();
    await page.locator(".place-chooser input[type=search]").fill("Stehcafé");
    await page.locator(".place-chooser [data-section=places] .place-chooser-row").first().click();
    await page.locator(".met-sheet").getByRole("button", { name: "Save" }).click();
    await expect(page.locator(".met-sheet")).toHaveCount(0);
    const link = card(page).getByRole("link", { name: new RegExp(`${LONG} Open ${LONG} in Maps`) });
    await expect(link).toHaveAttribute("href", /^(https:|geo:).*52\.4968/);
    await expect(link).toHaveAttribute("rel", /noopener/);
    // The long name stays inside the card and leaves the pencil whole.
    const [box, pencil] = [(await card(page).boundingBox())!, (await change(page).boundingBox())!];
    expect(pencil.width).toBe(44);
    expect(pencil.x + pencil.width).toBeLessThanOrEqual(box.x + box.width);
    expect(box.x + box.width).toBeLessThanOrEqual(page.viewportSize()!.width);
  });
}
