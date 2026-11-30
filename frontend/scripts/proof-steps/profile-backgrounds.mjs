import { expect } from "@playwright/test";

// Profile backgrounds on a deployed build without an account (docs/specs/profile-images.md
// "Backgrounds"): a profile's background fills the header circle and its People card, and a
// guest's own profile has no background or picture editor. The signed-in flows (upload, crop,
// sheets, private vs public per viewer) are proven by tests/real/profile-backgrounds.spec.ts.
export default async function profileBackgrounds(page, { caption }) {
  const main = page.locator("#main-content");
  const card = main.locator(".profile-card").first();
  await expect(card).toBeVisible();
  await expect(card.locator("img.cover").first()).toHaveAttribute("src", /.+/);
  caption("People cards show each profile's background behind the card, with the shade under the name.");
  await card.hover();
  await page.waitForTimeout(1400);

  await card.click();
  const header = page.locator(".profile-header").last();
  await expect(header.locator(".header-bg img")).toBeVisible();
  await expect(header.locator(".background-image")).toHaveAttribute("data-loaded", "true");
  caption("The profile header shows the background in its big rounded shape, cut off by the curve.");
  await page.waitForTimeout(1800);
  await expect(header.getByRole("button", { name: /Change (background|profile pictures)/ })).toHaveCount(0);

  await page.goto(new URL("/#people", page.url()).href);
  await page.getByRole("button", { name: "Your profile", exact: true }).click();
  await page.waitForTimeout(800);
  await expect(page.getByRole("button", { name: /Change (background|profile pictures)/ })).toHaveCount(0);
  caption("Without an account there is nothing to upload: no background or picture editor.");
  await page.waitForTimeout(1400);
}
