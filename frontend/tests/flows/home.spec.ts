import { expect, test } from "@playwright/test";

// Needs the Home WASM (scripts/build-home.sh); runs without it are skipped.
test.use({ timezoneId: "Europe/Berlin" });
async function open(page: import("@playwright/test").Page, scene: string, time: string) {
  await page.clock.setFixedTime(new Date(`${time}+01:00`));
  await page.goto(`/?home=on&design=refined&scene=${scene}`);
  await page.locator(".home-page").waitFor();
  const built = await page.locator(".home-section").first().waitFor({ timeout: 15_000 }).then(() => true, () => false);
  test.skip(!built, "Home WASM not built");
}

test("the first visit filters only on Apply; picks live in the filter menu alone", async ({ page }) => {
  await open(page, "visitor", "2026-12-28T11:00:00");
  const sent: string[] = [];
  page.on("request", (request) => sent.push(request.url() + (request.postData() ?? "")));
  const apply = page.getByRole("button", { name: "Apply filters" });
  await expect(apply).toBeDisabled();
  await page.locator('[data-tile="games"]').click();
  await page.locator('[data-tile="crafts"]').click();
  await expect(page.locator(".filter-count")).toHaveCount(0);
  await expect(page.getByText("Late Soup")).toBeVisible();
  await apply.click();
  await expect(page.locator(".filter-count")).toHaveText("2");
  await expect(page.getByText("Board Game Night").first()).toBeVisible();
  await expect(page.getByText("Late Soup")).toHaveCount(0);
  await expect(page.locator(".home-greeting button")).toHaveCount(0);
  await page.locator(".filter-fab").click();
  await page.locator('[data-choice="games"]').click();
  await expect(page.locator(".filter-count")).toHaveText("1");
  expect(sent.filter((request) => /board_games|interests=/.test(request))).toEqual([]);
});

test("a hidden card goes at once, and chats never show their words", async ({ page }) => {
  await open(page, "morning", "2026-12-28T08:10:00");
  await expect(page.getByRole("heading", { level: 1 })).toContainText("Good morning,");
  await expect(page.locator(".home-card.chats")).not.toContainText("See you soon!");
  const card = page.locator('[data-home-card="post:kickflip"]');
  await card.getByRole("button", { name: "Options for Milo" }).focus();
  await page.keyboard.press("Enter");
  await page.getByRole("menuitem", { name: "Not now" }).click();
  await expect(card).toHaveCount(0);
});

test("a picture opens its finer topics below the grid; they narrow it and count one by one", async ({ page }) => {
  await open(page, "visitor", "2026-12-28T11:00:00");
  const grid = page.locator(".home-tiles");
  const before = await grid.boundingBox();
  await page.locator('[data-tile="games"]').click();
  await page.locator('[data-tile="crafts"]').click();
  const crafts = page.getByRole("group", { name: "Crafts: what exactly?" });
  await expect(page.getByRole("group", { name: "Games: what exactly?" })).toBeVisible();
  await crafts.getByRole("button", { name: "Sewing" }).focus();
  await page.keyboard.press("Space");
  await expect(crafts.getByRole("button", { name: "Sewing" })).toHaveAttribute("aria-pressed", "true");
  // The last two pictures keep their rows; the topic stays chosen while its row is closed.
  await page.locator('[data-tile="tech"]').click();
  await expect(page.getByRole("group", { name: "Games: what exactly?" })).toHaveCount(0);
  await page.locator('[data-tile="tech"]').click();
  expect((await grid.boundingBox())!.height).toBe(before!.height);
  await page.getByRole("button", { name: "Apply filters" }).click();
  await expect(page.locator(".filter-count")).toHaveText("2");
  // Knitting is not sewing; games stay whole.
  await expect(page.locator(".home-section").first()).not.toContainText("28 Dec");
  await expect(page.getByText("Board Game Night").first()).toBeVisible();
  await page.locator(".filter-fab").click();
  await expect(page.locator('[data-choice="sewing"] input')).toBeChecked();
});
