import { expect, test } from "@playwright/test";
import { events, healthy, listen } from "../helpers";
import { openRefined } from "../refined";

// The People boards (docs/ui/refined); sizes come from them.
test("person card: the name and one small line over the picture", async ({ page }) => {
  await openRefined(page, "ProfileCard", "note");
  const card = page.getByRole("button", { name: "View Christopher Lee's profile" });
  await card.evaluate((node) => { node.parentElement!.style.width = "173px"; });
  await expect(card).toHaveCSS("width", "173px");
  await expect(card).toHaveCSS("height", "173px");
  await expect(card).toHaveCSS("border-radius", "24px");
  await expect(card.locator("strong")).toHaveText("Christopher");
  await expect(card.locator("strong")).toHaveCSS("font-size", "17px");
  await expect(card.locator(".card-note")).toHaveText("Host");
  await expect(card.locator(".card-note")).toHaveCSS("font-size", "13px");
  await expect(card).toHaveAccessibleDescription("Host");
  await healthy(page);
  await card.evaluate((node) => { node.style.width = "360px"; });
  await expect(card.locator("strong")).toHaveCSS("font-size", "24px");
});

test("person card: a long line stays inside, and today's card has none", async ({ page }) => {
  await openRefined(page, "ProfileCard", "noteLong");
  const card = page.locator(".profile-card");
  await card.evaluate((node) => { node.parentElement!.style.width = "160px"; });
  const [frame, note] = [(await card.boundingBox())!, (await card.locator(".card-note").boundingBox())!];
  expect(note.y).toBeGreaterThan(frame.y);
  expect(note.y + note.height).toBeLessThanOrEqual(frame.y + frame.height);
  await page.goto("/dev/preview/ProfileCard?chrome=0&variant=note&design=current");
  await expect(page.locator(".profile-card")).toBeVisible();
  await expect(page.locator(".card-note")).toHaveCount(0);
});

test("people beside each other: two on the phone, three from iPad on", async ({ page }) => {
  await openRefined(page, "PersonGrid");
  const cards = page.getByRole("list", { name: "Going" }).getByRole("button");
  await expect(cards).toHaveCount(5);
  for (const [width, columns] of [[358, 2], [640, 3]]) {
    await page.locator(".person-grid").evaluate((node, width) => { node.style.width = `${width}px`; }, width);
    await expect.poll(async () => new Set((await cards.evaluateAll((nodes) => nodes.map((node) => Math.round(node.getBoundingClientRect().left))))).size).toBe(columns);
  }
  const [first, second] = [(await cards.nth(0).boundingBox())!, (await cards.nth(1).boundingBox())!];
  expect(Math.round(second.x - first.x - first.width)).toBe(12);
  await listen(page);
  await cards.first().click();
  expect((await events(page)).length).toBe(1);
});

test("a person's pictures: rounded tiles, two on the phone, three from iPad on", async ({ page }) => {
  await openRefined(page, "PostGrid");
  const tiles = page.locator(".post-grid-tile");
  await expect(tiles.first()).toHaveCSS("border-radius", "22px");
  for (const [width, columns, size] of [[358, 2, 174], [640, 3, 206.67]]) {
    await page.locator(".post-grid-container").evaluate((node, width) => { node.style.width = `${width}px`; }, width);
    await expect.poll(async () => new Set(await tiles.evaluateAll((nodes) => nodes.map((node) => Math.round(node.getBoundingClientRect().left)))).size).toBe(columns);
    const [first, second] = [(await tiles.nth(0).boundingBox())!, (await tiles.nth(1).boundingBox())!];
    expect(first.width).toBeCloseTo(size, 0);
    expect(first.height).toBeCloseTo(first.width, 0);
    expect(second.x - first.x - first.width).toBeCloseTo(10, 0);
  }
});

test("requests: a heading, one card on a stack, named buttons on both sides", async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await openRefined(page, "PeopleRequests");
  await expect(page.getByRole("heading", { name: "Wants to message you" })).toBeVisible();
  await expect(page.getByTestId("request-position")).toContainText("1 of 4");
  const card = (await page.getByTestId("message-request-card").boundingBox())!;
  const [no, yes] = [page.getByRole("button", { name: "Decline message request from Jonas" }), page.getByRole("button", { name: "Accept message request from Jonas" })];
  expect((await no.boundingBox())!.x).toBeLessThan(card.x);
  expect((await yes.boundingBox())!.x).toBeGreaterThan(card.x + card.width - 1);
  await healthy(page);
  await yes.click();
  await expect(page.getByTestId("message-request-card")).toHaveAccessibleName(/^Mika/);
});
