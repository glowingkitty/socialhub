import { expect, test } from "@playwright/test";

test("the bare guest banner explains how to browse without a signup", async ({ page }) => {
  await page.goto("/dev/preview/GuestIntro?chrome=0");
  await expect(page.getByRole("heading", { name: "SocialHub" })).toBeVisible();
  await expect(page.getByRole("button", { name: "Sign up" })).toBeVisible();
  await page.getByText("Or learn more", { exact: true }).click();
  await expect(page.getByText(/Browse public profiles and posts as a guest/)).toBeVisible();
  expect(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBe(true);
});
