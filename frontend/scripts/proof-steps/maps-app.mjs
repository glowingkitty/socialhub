import { expect } from "@playwright/test";

// Settings → Appearance → Default maps app, and Navigate listing it first. Run with --hash spaces.
export default async function (page, { checkpoint, caption }) {
  // The recorder runs Linux Chromium; show the Apple-device behaviour.
  await page.evaluate(() => Object.defineProperty(navigator, "platform", { get: () => "iPhone" }));
  const openNavigate = async () => {
    await page.getByRole("button", { name: "View xHain Hack & Makespace", exact: true }).click();
    const space = page.getByRole("region", { name: "Space details" });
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

  const url = new URL(page.url());
  url.hash = "people";
  await page.goto(url.href);
  await page.evaluate(() => Object.defineProperty(navigator, "platform", { get: () => "iPhone" }));
  await page.getByRole("button", { name: /Open (settings|menu)/i }).click();
  await page.locator('[data-settings-group="appearance"]').click();
  const setting = page.getByRole("group", { name: "Default maps app" });
  await setting.scrollIntoViewIfNeeded();
  await expect(setting.getByRole("button", { name: "Google Maps" })).toHaveAttribute("aria-pressed", "true");
  caption("Settings, Appearance: Default maps app, Google Maps or Apple Maps.");
  await checkpoint("setting-google");
  await setting.getByRole("button", { name: "Apple Maps" }).click();
  await expect(setting.getByRole("button", { name: "Apple Maps" })).toHaveAttribute("aria-pressed", "true");
  caption("Choosing Apple Maps.");
  await checkpoint("setting-apple");

  url.hash = "spaces";
  await page.goto(url.href);
  await page.evaluate(() => Object.defineProperty(navigator, "platform", { get: () => "iPhone" }));
  sheet = await openNavigate();
  await expect(sheet.getByRole("link").first()).toHaveText("Apple Maps");
  caption("Now Navigate lists Apple Maps first.");
  await checkpoint("navigate-apple-first");
}
