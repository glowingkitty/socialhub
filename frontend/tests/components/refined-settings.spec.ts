import { expect, test, type Page } from "@playwright/test";
import { openRefined } from "../refined";

const wide = (page: Page) => page.viewportSize()!.width >= 900;
async function openSettings(page: Page, theme = "dark") {
  await page.goto(`/people?design=refined&theme=${theme}`);
  await page.getByRole("button", { name: "Open menu" }).click();
  const menu = page.getByRole("dialog", { name: "Settings" });
  await expect(menu).toBeVisible();
  return menu;
}
const opener = (page: Page, id: string) => page.locator(`[data-settings-group="${id}"] button`);

test("the menu has the board's groups in the board's order", async ({ page }) => {
  const menu = await openSettings(page);
  await expect(menu.locator(".settings-menu-caption")).toHaveText(["You", "Your safety", "This app", "Help"]);
  const labels = await menu.locator("[data-settings-group] .settings-row-label").allTextContents();
  const board = ["Account", "Plan and billing", "Cross-posting", "Privacy", "Security", "Notifications", "Appearance", "AI", "Storage and data", "Backups", "Learn more", "Report a problem", "Legal"];
  // The demo has no billing, so that row is missing there.
  expect(labels).toEqual(board.filter((label) => label !== "Plan and billing" || labels.includes(label)));
  await expect(menu.locator('[data-settings-group="appearance"] .settings-row-value')).not.toBeEmpty();
  expect((await menu.locator('[data-settings-group="privacy"]').boundingBox())!.height).toBe(60);
  await expect(menu.locator('[data-settings-group="privacy"] .settings-row-icon')).toHaveCSS("background-color", "rgb(47, 109, 114)");
});

test("connected networks: small round tiles in one colour, named for a screen reader", async ({ page }) => {
  await openRefined(page, "RefinedSettingsMenu");
  const networks = page.getByRole("img", { name: "Mastodon and Bluesky" });
  await expect(networks.locator("> span")).toHaveCount(2);
  for (const tile of await networks.locator("> span").all()) {
    expect(await tile.boundingBox()).toMatchObject({ width: 26, height: 26 });
    await expect(tile).toHaveCSS("background-color", "rgb(74, 44, 32)");
    await expect(tile.locator("span")).toHaveCSS("background-color", "rgb(246, 177, 142)");
  }
});

test("opening settings with a tap shows no keyboard ring", async ({ page }) => {
  const menu = await openSettings(page);
  const close = menu.getByRole("button", { name: "Close settings" });
  await expect(close).toBeFocused();
  expect(await close.evaluate((button) => button.matches(":focus-visible"))).toBe(false);
});

test("settings without a row on the board stay one tap further inside", async ({ page }) => {
  const menu = await openSettings(page);
  for (const [parent, child, title] of [["storage", "data", "Export and import"], ["legal", "removal", "Request removal"], ["legal", "about", "About"]]) {
    await opener(page, parent).click();
    await opener(page, child).click();
    await expect(menu.getByRole("heading", { name: title, level: 2 })).toBeVisible();
    await page.keyboard.press("Escape");
    await expect(opener(page, child)).toBeFocused();
    await page.keyboard.press("Escape");
    await expect(menu.locator("[data-settings-page]")).toHaveCount(0);
  }
  await opener(page, "account").click();
  await expect(opener(page, "delete")).toHaveText("Delete account");
});

test("privacy: who can reach you and what others see, as on the board", async ({ page }) => {
  const menu = await openSettings(page);
  await opener(page, "privacy").click();
  const labels = (testId: string) => menu.getByTestId(testId).locator(".settings-row-label");
  expect((await labels("privacy-reach").allTextContents()).slice(0, 3)).toEqual(["Message requests", "Calls", "Blocked people"]);
  // Read receipts need an account, so the demo has no such row.
  expect((await labels("privacy-seen").allTextContents()).slice(0, 2)).toEqual(["Last active", "Where you are shown"]);
  await menu.getByTestId("message-requests-row").click();
  const sheet = page.locator("dialog[open]");
  await sheet.getByRole("switch", { name: "Message requests" }).click();
  await page.keyboard.press("Escape");
  await expect(menu.getByTestId("message-requests-row")).toContainText("Off");
  await menu.getByTestId("calls-row").click();
  await expect(page.locator("dialog[open]").getByRole("switch")).toHaveCount(1);
});

test("a laptop shows the list and the open page side by side, with the bar below the list", async ({ page }) => {
  const menu = await openSettings(page);
  await opener(page, "privacy").click();
  const list = menu.locator(".refined-settings-list"), pane = menu.locator(".refined-settings-pane");
  const box = (await pane.boundingBox())!;
  if (!wide(page)) {
    expect(box.x).toBe(0);
    expect(box.width).toBe(page.viewportSize()!.width);
    return;
  }
  expect(box).toMatchObject({ x: 400, y: 16 });
  expect((await list.boundingBox())!.width).toBe(400);
  await opener(page, "security").click();
  await expect(pane.getByRole("heading", { name: "Security", level: 2 })).toBeVisible();
  const nav = page.getByRole("navigation", { name: "Main navigation" });
  expect(await nav.boundingBox()).toMatchObject({ x: 12, width: 376 });
  await nav.getByRole("link", { name: "People" }).click();
  await expect(menu).toHaveCount(0);
});
