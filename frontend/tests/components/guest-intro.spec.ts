import { expect, test } from "@playwright/test";

test("the bare guest banner explains how to browse without a signup", async ({ page }) => {
  await page.goto("/dev/preview/GuestIntro?chrome=0");
  await expect(page.getByRole("heading", { name: "SocialHub" })).toBeVisible();
  await expect(page.getByRole("button", { name: "Sign up" })).toBeVisible();
  await page.getByText("Or learn more", { exact: true }).click();
  await expect(page.getByText(/Browse public profiles and posts as a guest/)).toBeVisible();
  expect(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBe(true);
});

test("the banner asks guests with local data to sign up for sync", async ({ page }) => {
  await page.goto("/dev/preview/GuestIntro?chrome=0&variant=withData");
  await expect(page.getByRole("button", { name: "Sign up to sync" })).toBeVisible();
  const note = page.getByRole("complementary", { name: "Guest data" });
  await expect(note).toBeVisible();
  await expect(note).toContainText("Saved only in this browser");
  await expect(note).toContainText("Sign up to sync across devices.");
  // Its own card with an icon, not loose text under the buttons.
  await expect(note.locator("svg")).toHaveCount(1);
  expect(await note.evaluate((element) => getComputedStyle(element).borderStyle)).toBe("solid");
});

test("the landing page has no legal links; they live in Settings → Legal", async ({ page }) => {
  await page.goto("/dev/preview/GuestIntro?chrome=0&variant=withData");
  for (const name of ["Imprint", "Terms of Use", "Privacy Policy", "Community Guidelines"]) {
    await expect(page.locator(".guest-intro").getByRole("link", { name })).toHaveCount(0);
  }
});
