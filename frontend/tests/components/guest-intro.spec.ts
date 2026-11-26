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
  await expect(page.getByText(/Clearing site data removes your guest contacts and access to your chats/)).toBeVisible();
});
