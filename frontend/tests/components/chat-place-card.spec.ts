import { expect, test } from "@playwright/test";
import { earlierLook, openRefined } from "../refined";

test("refined: picture, name, address and Navigate, without contacting map providers", async ({ page }) => {
  const mapRequests: string[] = [];
  page.on("request", (request) => { if (/openstreetmap|maps\.apple|google\.com\/maps/.test(request.url()) && !request.url().includes("/map-icons/")) mapRequests.push(request.url()); });
  await openRefined(page, "ChatPlaceCard");
  const card = page.locator(".chat-place-look");
  await expect(card).toContainText("Canal Repair Café");
  await expect(card).toContainText("Musterstraße 12, 10115 Berlin");
  await expect(card.locator(".navigate-round")).toBeVisible();
  expect(await card.evaluate((element) => element.scrollWidth <= element.clientWidth)).toBe(true);
  expect(mapRequests).toEqual([]);
});

test.describe("the earlier card", () => {
earlierLook(test, "its two map links and their icons; the refined card is tested above");

test("the bare card shows the address, platform links and icons without contacting map providers", async ({ page }) => {
  const mapRequests: string[] = [];
  page.on("request", (request) => {
    if (/openstreetmap|maps\.apple|google\.com\/maps/.test(request.url()) && !request.url().includes("/map-icons/")) {
      mapRequests.push(request.url());
    }
  });
  for (const [variant, second] of [["default", "OpenStreetMap"], ["apple", "Apple Maps"]] as const) {
    await page.goto(`/dev/preview/ChatPlaceCard?chrome=0${variant === "apple" ? "&variant=apple" : ""}`);
    const card = page.locator('[data-component="ChatPlaceCard"]');
    await expect(card).toContainText("Canal Repair Café");
    await expect(card).toContainText("Musterstraße 12");
    await expect(card).toContainText("10115 Berlin");
    await expect(card.getByRole("link")).toHaveText(["Google Maps", second]);
    await expect(card.locator("a img")).toHaveCount(2);
    expect(await card.locator("a img").evaluateAll((icons) =>
      icons.every((icon) => (icon as HTMLImageElement).naturalWidth > 0))).toBe(true);
    const google = new URL((await card.getByRole("link", { name: "Google Maps" }).getAttribute("href"))!);
    expect(google.searchParams.get("query")).toBe("52.5321,13.3849");
    expect(decodeURIComponent(google.hash.slice(1))).toBe("Canal Repair Café");
    if (variant === "apple") {
      const maps = new URL((await card.getByRole("link", { name: second }).getAttribute("href"))!);
      expect(maps.hostname).toBe("maps.apple.com");
      expect(maps.searchParams.get("ll")).toBe("52.5321,13.3849");
      expect(maps.searchParams.get("q")).toBe("Canal Repair Café");
    } else {
      await expect(card.getByRole("link", { name: second })).toHaveAttribute("href", /mlat=52\.5321&mlon=13\.3849/);
    }
    await card.getByRole("link", { name: "Google Maps" }).focus();
    await expect(card.getByRole("link", { name: "Google Maps" })).toBeFocused();
    expect(await card.evaluate((element) => element.scrollWidth <= element.clientWidth)).toBe(true);
  }
  await page.goto("/dev/preview/MessageBubble?chrome=0&variant=legacyPlace");
  const legacy = page.locator(".chat-place-card");
  await expect(legacy).toContainText("xHain Hack & Makespace");
  await expect(legacy.locator(".chat-place-address")).toHaveCount(0);
  await expect(legacy.getByRole("link").first()).toHaveAttribute("href", /query=52\.51325%2C13\.45375/);
  expect(mapRequests).toEqual([]);
});
});
