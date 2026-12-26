import { expect, test } from "@playwright/test";
import { openRefined } from "../refined";

// Sizes come from the boards (docs/ui/refined); change them there first.
test("section heading: a round icon, a small line and the title", async ({ page }) => {
  await openRefined(page, "SectionHeader");
  const heading = page.getByRole("heading", { name: "Events nearby Berlin", level: 2 });
  await expect(heading).toHaveCSS("font-size", "21px");
  await expect(heading).toHaveCSS("font-weight", "600");
  await expect(heading.locator(".section-glyph")).toHaveCSS("width", "44px");
  await expect(heading.locator(".section-kicker")).toHaveCSS("font-size", "13px");
  await expect(heading.locator("[data-lucide='map-pin']")).toBeVisible();
});

test("the same heading keeps today's look without the switch", async ({ page }) => {
  await page.goto("/dev/preview/SectionHeader?chrome=0&variant=title&design=current");
  const heading = page.getByRole("heading", { name: "You’re going" });
  await expect(heading).toHaveCSS("font-size", "20px");
  await expect(heading.locator(".section-glyph")).toHaveCSS("width", "36px");
  await expect(heading.locator("[data-lucide]")).toHaveCount(0);
});

test("round buttons say what they do and show it on the keyboard", async ({ page }) => {
  await openRefined(page, "RoundButton", "soft");
  const call = page.getByRole("button", { name: "Call" });
  expect(await call.boundingBox()).toMatchObject({ width: 60, height: 60 });
  await page.keyboard.press("Tab");
  await expect(call).toBeFocused();
  await expect(call).toHaveCSS("outline-style", "solid");
});

test("three-button row: one wide main button between two round ones, also with a long word", async ({ page }) => {
  await openRefined(page, "ActionRow");
  const main = (await page.getByRole("button", { name: "Message" }).boundingBox())!;
  const row = (await page.locator(".action-row").boundingBox())!;
  expect(main.height).toBe(60);
  expect(main.width).toBe(Math.min(200, row.width - 2 * 72));
  await expect(page.getByRole("button", { name: "Close friend. Change how you know each other" })).toBeVisible();
  await openRefined(page, "ActionRow", "long");
  expect((await page.locator(".action-row").evaluate((row) => row.scrollWidth - row.clientWidth))).toBe(0);
});

test("choices are real radio buttons in one scrolling row", async ({ page }) => {
  await openRefined(page, "ChoicePills");
  const row = page.getByRole("radiogroup", { name: "Show" });
  await expect(row.getByRole("radio", { name: "Nearby" })).toBeChecked();
  expect((await row.locator(".choice-pill").first().boundingBox())!.height).toBe(42);
  const tops = await row.locator(".choice-pill").evaluateAll((pills) => pills.map((pill) => pill.getBoundingClientRect().top));
  expect(new Set(tops).size).toBe(1);
  await page.evaluate(() => document.addEventListener("preview-action", (event) => { document.body.dataset.action = (event as CustomEvent).detail; }));
  await row.getByRole("radio", { name: "Nearby" }).focus();
  await page.keyboard.press("ArrowRight");
  await expect(page.locator("body")).toHaveAttribute("data-action", "close");
  await openRefined(page, "ChoicePills", "interests");
  await expect(page.getByRole("checkbox", { name: "Climbing" })).toBeChecked();
});

test("tags wrap and carry their icon", async ({ page }) => {
  await openRefined(page, "InterestChips");
  const tags = page.locator(".interest-chip");
  expect((await tags.first().boundingBox())!.height).toBe(38);
  await expect(tags.locator("[data-lucide]")).toHaveCount(await tags.count());
});

test("you met here: the card opens the place, only the pencil changes it", async ({ page }) => {
  await openRefined(page, "MetCard");
  await page.evaluate(() => document.addEventListener("preview-action", (event) => { document.body.dataset.action = (event as CustomEvent).detail; }));
  const open = page.getByRole("button", { name: "You met here in June 2025 Neighbourhood Garden Open space page" });
  const change = page.getByRole("button", { name: "Change where you met", exact: true });
  await expect(page.locator("button button, button a, a button")).toHaveCount(0);
  await open.click();
  await expect(page.locator("body")).toHaveAttribute("data-action", "open");
  await page.keyboard.press("Tab");
  await expect(change).toBeFocused();
  await page.keyboard.press("Enter");
  await expect(page.locator("body")).toHaveAttribute("data-action", "met");
  const size = (await change.boundingBox())!;
  expect([size.width, size.height]).toEqual([44, 44]);
  // Without a page of its own the card leads to the place in Maps.
  await openRefined(page, "MetCard", "map");
  await expect(page.getByRole("link", { name: "You met here in June 2025 Neighbourhood Garden Open Neighbourhood Garden in Maps" })).toHaveAttribute("href", /^https:/);
  await expect(change).toBeVisible();
  await openRefined(page, "MetCard", "readOnly");
  await expect(page.locator(".met-card")).toContainText("Neighbourhood Garden");
  await expect(page.getByRole("button")).toHaveCount(0);
});

for (const theme of ["dark", "light"] as const) {
  test(`item card: one size, the whole card opens it, its button stays its own (${theme})`, async ({ page }) => {
    await page.addInitScript(() => document.addEventListener("preview-action", (event) => { document.documentElement.dataset.action = (event as CustomEvent).detail; }));
    const heights = [];
    for (const variant of ["", "going", "space", "long"]) {
      await openRefined(page, "ItemCard", variant, theme);
      heights.push((await page.locator(".item-card").boundingBox())!.height);
    }
    expect(new Set(heights)).toEqual(new Set([306]));
    await openRefined(page, "ItemCard", "", theme);
    // The title's button lies over the whole card, so a tap on the picture is a tap on it.
    const picture = (await page.locator(".item-card-picture").boundingBox())!;
    await page.mouse.click(picture.x + picture.width / 2, picture.y + picture.height / 2);
    await expect(page.locator("html")).toHaveAttribute("data-action", "open");
    await page.getByRole("button", { name: "Join" }).click();
    await expect(page.locator("html")).toHaveAttribute("data-action", "action");
  });
}

test("item card text: title, details and the People name weight", async ({ page }) => {
  await openRefined(page, "ProfileCard");
  const weight = await page.locator(".profile-card strong").first().evaluate((node) => getComputedStyle(node).fontWeight);
  for (const variant of ["", "space"]) {
    await openRefined(page, "GatheringCard", variant);
    await expect(page.locator(".item-card-title")).toHaveCSS("font-size", "16px");
    await expect(page.locator(".item-card-title")).toHaveCSS("font-weight", weight);
    await expect(page.locator(".item-card-meta")).toHaveCSS("font-size", "13px");
  }
});

test("events and spaces use the same card", async ({ page }) => {
  await openRefined(page, "GatheringCard");
  await expect(page.locator(".item-card-tile")).toContainText("23");
  await expect(page.getByRole("button", { name: "Join" })).toBeVisible();
  await openRefined(page, "GatheringCard", "space");
  await expect(page.locator(".item-card-tile")).toContainText("4.8");
  await expect(page.getByRole("button", { name: /^Saved?$/ })).toBeVisible();
});
