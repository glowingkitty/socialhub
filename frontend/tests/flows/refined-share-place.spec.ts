import { expect, test } from "../refined";
import type { Page } from "@playwright/test";
import { HERE, mockPlaces, stored } from "../contact-helpers";

// A place in a chat, chosen like "Where you met" (docs/ui/refined, board PhShPlace).
async function open(page: Page) {
  await page.goto("/?design=refined&panel=chat:christopher#chats");
  await page.locator(".composer-action-toggle").click();
  await page.getByRole("button", { name: "Share a place", exact: true }).click();
  const sheet = page.locator("dialog.place-sheet");
  await expect(sheet).toBeVisible();
  return { sheet, tiles: sheet.getByRole("list", { name: "Nearby places" }).getByRole("button"), share: sheet.getByRole("button", { name: "Share", exact: true }) };
}
const log = (page: Page) => page.getByRole("log", { name: "Messages" });

test.describe("with your position", () => {
  test.beforeEach(async ({ context }) => { await context.grantPermissions(["geolocation"]); await context.setGeolocation(HERE); });

  test("SocialHub's own places come first, the nearest is chosen, and the space arrives as its card", async ({ page }) => {
    await mockPlaces(page);
    const { sheet, tiles, share } = await open(page);
    await expect(tiles).toHaveCount(3);
    await expect(tiles.first()).toContainText("xHain Hack & Makespace");
    await expect(tiles.first()).toHaveAttribute("aria-pressed", "true");
    await expect(sheet.getByRole("heading")).toContainText("xHain Hack & Makespace");
    // The old picker is gone, and nothing was sent by opening the sheet.
    await expect(sheet.locator(".place-picker, .leaflet-container")).toHaveCount(0);
    const before = await log(page).locator(".message-row").count();
    if (process.env.SHOT) { await page.waitForTimeout(600); await page.screenshot({ path: `test-results/x/${test.info().project.name}-sheet.png`, scale: "css" }); }
    await tiles.nth(1).click();
    await expect(sheet.getByRole("heading")).not.toContainText("xHain");
    await tiles.first().click();
    expect(await log(page).locator(".message-row").count()).toBe(before);
    await share.click();
    await expect(sheet).toHaveCount(0);
    const card = log(page).locator(".chat-place-look").last();
    await expect(card).toContainText("xHain Hack & Makespace");
    await expect(card.locator("img")).toBeVisible();
    await expect(card.locator(".navigate-round")).toBeVisible();
    if (process.env.SHOT) { await page.waitForTimeout(600); await page.screenshot({ path: `test-results/x/${test.info().project.name}-card.png`, scale: "css" }); }
    const chats = (await stored(page)).conversations as { id: string; messages: { shared?: unknown; place?: unknown }[] }[];
    expect(chats.find(({ id }) => id === "christopher")!.messages.at(-1)).toMatchObject({ shared: { kind: "space", name: "xHain Hack & Makespace" } });
    await card.getByRole("button", { name: "Open space xHain Hack & Makespace" }).click();
    await expect(page).toHaveURL(/panel=space/);
  });

  test("any other place goes with its name, address and Navigate", async ({ page }) => {
    await mockPlaces(page);
    const { sheet, share } = await open(page);
    await sheet.getByRole("button", { name: "Search a place or event" }).click();
    const search = page.getByRole("dialog", { name: "Add a place" });
    await search.getByRole("searchbox").fill("Drawing Room");
    await search.getByRole("button", { name: /^Drawing Room Café/ }).click();
    await expect(search).toHaveCount(0);
    await expect(sheet.getByRole("heading")).toContainText("Drawing Room Café");
    await share.click();
    const card = log(page).locator(".chat-place-look").last();
    await expect(card).toContainText("Drawing Room Café");
    await expect(card).toContainText("Oranienstraße 7, 10997 Berlin");
    await expect(card.locator(".navigate-round")).toBeVisible();
    // The message shows a drawn picture: no map tiles are fetched for it.
    await expect(card.locator(".map-preview")).toHaveCount(0);
    if (process.env.SHOT) { await page.waitForTimeout(600); await page.screenshot({ path: `test-results/x/${test.info().project.name}-place.png`, scale: "css" }); }
  });
});

test("without your position there is a way to look again and the search; closing sends nothing", async ({ page }) => {
  await mockPlaces(page);
  await page.addInitScript(() => {
    navigator.geolocation.getCurrentPosition = (_done, fail) => fail?.({ code: 1, message: "denied", PERMISSION_DENIED: 1, POSITION_UNAVAILABLE: 2, TIMEOUT: 3 });
  });
  const { sheet, share } = await open(page);
  await expect(sheet.getByRole("heading")).toHaveText("Share a place");
  await expect(share).toBeDisabled();
  await expect(sheet.getByRole("button", { name: "Show what’s near me" })).toBeVisible();
  await sheet.getByRole("button", { name: "Close", exact: true }).click();
  await expect(sheet).toHaveCount(0);
  await expect(log(page).locator(".chat-place-look")).toHaveCount(0);
});

test("the contact form asks where you met with the same sheet, and the place can be taken away", async ({ page }) => {
  await mockPlaces(page);
  await page.goto("/dev/preview/ContactForm?chrome=0&design=refined&theme=dark");
  await expect(page.locator(".place-picker")).toHaveCount(0);
  await page.getByRole("button", { name: "Add where you met" }).click();
  await page.locator("dialog.place-sheet").getByRole("button", { name: "Search a place or event" }).click();
  const search = page.getByRole("dialog", { name: "Add a place" });
  await search.getByRole("searchbox").fill("Drawing Room");
  await search.getByRole("button", { name: /^Drawing Room Café/ }).click();
  await page.locator("dialog.place-sheet").getByRole("button", { name: "Save", exact: true }).click();
  await expect(page.locator("dialog.met-sheet")).toHaveCount(0);
  await expect(page.locator(".met-card")).toContainText("Drawing Room Café");
  if (process.env.SHOT) await page.screenshot({ path: `test-results/x/${test.info().project.name}-form.png`, scale: "css", fullPage: true });
  // The pencil opens the place with its date.
  await page.getByRole("button", { name: "Change where you met" }).click();
  await expect(page.locator("dialog.met-sheet .met-sheet-when")).toBeVisible();
  await page.locator("dialog.met-sheet").getByRole("button", { name: "Close", exact: true }).click();
  await page.getByRole("button", { name: "Remove place" }).click();
  await expect(page.locator(".met-card")).toHaveCount(0);
});

test("the place of an own post is changed in the new picker", async ({ page }) => {
  await mockPlaces(page);
  await page.goto("/dev/preview/PostEditDialog?chrome=0&design=refined&theme=dark");
  await page.getByRole("button", { name: /^(Change|Add) place$/ }).click();
  await expect(page.locator(".place-picker")).toHaveCount(0);
  const search = page.getByRole("dialog", { name: "Add a place" });
  await search.getByRole("searchbox").fill("Drawing Room");
  await search.getByRole("button", { name: /^Drawing Room Café/ }).click();
  await expect(page.locator(".post-edit-place-label")).toContainText("Drawing Room Café");
});
