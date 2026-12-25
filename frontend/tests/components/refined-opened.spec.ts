import { expect, test } from "@playwright/test";
import { events, healthy, listen } from "../helpers";
import { openRefined } from "../refined";

// An opened event and space (docs/ui/refined, PhEvA, PhSpA, SecPhE1…, SecPhS1…); sizes come from the boards.
const tab = (name: string) => ({ name, exact: true });

test("event: cover, title, friends, date, space and three buttons", async ({ page }) => {
  await openRefined(page, "EventOpen");
  await expect(page.getByRole("heading", { level: 1 })).toHaveCSS("font-size", "28px");
  await expect(page.locator(".opened-cover")).toHaveCSS("border-radius", "32px");
  await expect(page.locator(".opened-fact").first()).toHaveCSS("height", "44px");
  await expect(page.getByTestId("event-space-card")).toHaveCSS("height", "92px");
  await expect(page.getByTestId("event-space-card")).toContainText("800 m");
  await expect(page.getByRole("button", { name: "Join event" })).toHaveCSS("height", "60px");
  await expect(page.getByRole("tab")).toHaveText(["About", "People", "Place", "More events"]);
  await healthy(page);

  await listen(page, "preview-action", "window");
  await page.getByRole("button", { name: "3 friends are going. Show people" }).click();
  await expect(page.getByRole("tab", tab("People"))).toHaveAttribute("aria-selected", "true");
  await page.getByRole("list", { name: "People you know who are going" }).getByRole("button").first().click();
  await page.getByRole("button", { name: "View xHain Hack & Makespace" }).first().click();
  await page.getByRole("button", { name: "Back to Events" }).click();
  expect(await events(page)).toEqual(["person:christopher", "space:xhain", "back"]);
});

test("event: without a space a map card, a hidden address stays hidden", async ({ page }) => {
  await openRefined(page, "EventOpen", "noSpace");
  await expect(page.getByTestId("event-space-card")).toHaveCount(0);
  await expect(page.locator(".opened-head .map-card")).toContainText("Am Friedrichshain 1, Berlin");
  await openRefined(page, "EventOpen", "hidden");
  await expect(page.locator(".opened-head .map-card")).toHaveAttribute("data-address-hidden", "true");
  await page.getByRole("tab", tab("Place")).click();
  await expect(page.getByTestId("address-hidden")).toBeVisible();
  await expect(page.locator(".navigate-round")).toHaveCount(0);
});

test("event: people who are interested, a long title, light and dark", async ({ page }) => {
  await openRefined(page, "EventOpen", "interested");
  await expect(page.getByRole("button", { name: "Lena is interested. Show people" })).toBeVisible();
  for (const theme of ["dark", "light"] as const) {
    await openRefined(page, "EventOpen", "long", theme);
    await expect(page.locator(".opened-facts")).toContainText("Cancelled");
    expect(await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth)).toBeLessThanOrEqual(0);
    await healthy(page);
  }
});

test("space: rating, opening hours as a week, navigate, save and share", async ({ page }) => {
  await openRefined(page, "SpaceOpen", "week");
  await expect(page.locator(".space-rating")).toContainText("4.8");
  await expect(page.locator(".hours-week [data-open]")).toHaveCount(3);
  await expect(page.locator(".hours-week")).toHaveAccessibleName("Open on Monday, Friday, and Saturday");
  await expect(page.getByRole("link", { name: "Navigate, 800 m away" }).or(page.getByRole("button", { name: "Navigate, 800 m away" })).first()).toHaveCSS("height", "60px");
  await expect(page.getByRole("button", tab("Save"))).toHaveCSS("height", "60px");
  await expect(page.getByRole("tab")).toHaveText(["Events", "About", "People", "Communities"]);
  await expect(page.locator(".hours-list > div")).toHaveCount(7);
  await healthy(page);
});

test("space: hours in words stay words; saves are no stars; a city is no distance", async ({ page }) => {
  await openRefined(page, "SpaceOpen", "words");
  await expect(page.locator(".hours-week")).toHaveCount(0);
  await expect(page.locator(".opened-head")).toContainText("Open today · Community kitchen");
  await openRefined(page, "SpaceOpen", "saved");
  await expect(page.locator(".space-rating svg")).toHaveCount(0);
  await expect(page.locator(".space-rating")).toContainText("3 saved");
  await expect(page.getByRole("button", tab("Saved"))).toHaveAttribute("aria-pressed", "true");
  await expect(page.locator(".navigate-round").first()).toHaveAccessibleName("Navigate");
});

test("pictures beside each other keep their credits", async ({ page }) => {
  await page.route(/space-photos|catalog-photos|\/photos\//, (route) => route.fulfill({ contentType: "image/svg+xml", body: '<svg xmlns="http://www.w3.org/2000/svg" width="40" height="30"><rect width="40" height="30" fill="#24707a"/></svg>' }));
  await openRefined(page, "SpaceOpen", "photos");
  await expect(page.locator(".opened-count")).toHaveText("4");
  await expect(page.locator(".opened-section .picture-mosaic img")).toHaveCount(4);
  await expect(page.locator(".picture-credits li")).toHaveCount(4);
  await healthy(page);
});

test("navigate: a map, the distance and two maps apps; one app needs no question", async ({ page }) => {
  await openRefined(page, "NavigateAction");
  await page.getByRole("button", { name: "Navigate, 2.1 km away" }).click();
  const sheet = page.getByRole("dialog", { name: "2.1 km to xHain Hack & Makespace" });
  await expect(sheet.locator(".map-preview")).toBeVisible();
  await expect(sheet.getByRole("link", { name: "Apple Maps" })).toHaveAttribute("href", /^maps:/);
  await expect(sheet.getByRole("link", { name: "Google Maps" })).toHaveAttribute("href", /google\.com\/maps/);
  await openRefined(page, "NavigateAction", "other");
  await expect(page.getByRole("link", { name: "Navigate, 2.1 km away" })).toHaveAttribute("href", /google\.com\/maps/);
});

test("an opened event speaks German: its section and its date", async ({ page }) => {
  await page.addInitScript(() => localStorage.setItem("socialhub-language", "de"));
  await openRefined(page, "EventOpen");
  await expect(page.getByRole("tab", { name: "Über das Event" })).toBeVisible();
  await expect(page.locator(".opened-fact").first()).toHaveText(/^(Mo|Di|Mi|Do|Fr|Sa|So)\., \d{1,2}\. /);
});
