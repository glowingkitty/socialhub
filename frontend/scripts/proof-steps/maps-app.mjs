import { expect } from "@playwright/test";

/** Pretend to be an iPhone (a hash change keeps the page, so the property may already be set). */
const apple = (page) => page.evaluate(() => {
  if (navigator.platform !== "iPhone") Object.defineProperty(navigator, "platform", { get: () => "iPhone", configurable: true });
});

// Settings → Appearance → Default maps app, and Navigate listing it first. Run with --hash spaces.
export default async function (page, { checkpoint, caption }) {
  // The recorder runs Linux Chromium; show the Apple-device behaviour.
  await apple(page);
  const openNavigate = async () => {
    const space = page.getByRole("region", { name: "Space details" });
    // After a reload the space pane may already be open, or Settings may still be on top.
    for (let i = 0; i < 3 && !(await space.isVisible()) && (await page.getByRole("dialog").count()); i++) {
      await page.keyboard.press("Escape");
      await page.waitForTimeout(300);
    }
    if (!(await space.isVisible())) await page.getByRole("button", { name: "View xHain Hack & Makespace", exact: true }).click();
    await space.locator(".gathering-action-row").getByText("Navigate", { exact: true }).scrollIntoViewIfNeeded();
    await space.getByRole("button", { name: "Navigate", exact: true }).click();
    const sheet = page.getByRole("dialog", { name: "Navigate" });
    await expect(sheet.getByRole("link").first()).toBeInViewport({ ratio: 1 });
    return sheet;
  };
  let sheet = await openNavigate();
  await expect(sheet.getByRole("link").first()).toHaveText("Google Maps");
  caption("Navigate lists Google Maps first: the default maps app.");
  await checkpoint("navigate-google-first");

  // A full load (the open space pane hides the settings button on a phone).
  const url = new URL(page.url());
  url.searchParams.set("step", "settings");
  url.hash = "people";
  await page.goto(url.href);
  await apple(page);
  // Like tests/settings.ts openSettings: step out of an open pane first, retry while the shell settles.
  const opener = page.locator('button[aria-label="Open menu"]:visible,button[aria-label="Open settings"]:visible');
  for (let i = 0; i < 4 && (await opener.count()) === 0; i++) { await page.keyboard.press("Escape"); await page.waitForTimeout(200); }
  const menu = page.getByRole("dialog", { name: "Settings" });
  await expect(async () => {
    if (!(await menu.isVisible())) {
      if ((await opener.count()) === 0) await page.keyboard.press("Escape");
      await opener.first().click({ timeout: 2_000 });
    }
    await expect(menu).toBeVisible({ timeout: 2_000 });
  }).toPass({ timeout: 30_000 });
  await menu.getByRole("button", { name: "Appearance", exact: true }).click();
  const setting = page.getByRole("group", { name: "Default maps app" });
  await setting.scrollIntoViewIfNeeded();
  await expect(setting.getByRole("button", { name: "Google Maps" })).toHaveAttribute("aria-pressed", "true");
  caption("Settings, Appearance: Default maps app, Google Maps or Apple Maps.");
  await checkpoint("setting-google");
  await setting.getByRole("button", { name: "Apple Maps" }).click();
  await expect(setting.getByRole("button", { name: "Apple Maps" })).toHaveAttribute("aria-pressed", "true");
  await page.waitForTimeout(600); // the pressed style settles before the shot
  caption("Choosing Apple Maps.");
  await checkpoint("setting-apple");

  await page.waitForTimeout(1500); // the sealed setting is saved
  url.searchParams.set("step", "navigate");
  url.searchParams.set("panel", "space:xhain");
  url.hash = "spaces";
  await page.goto(url.href);
  await apple(page);
  sheet = await openNavigate();
  await expect(sheet.getByRole("link").first()).toHaveText("Apple Maps");
  caption("Now Navigate lists Apple Maps first.");
  await checkpoint("navigate-apple-first");
}
