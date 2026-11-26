import { expect, test } from "@playwright/test";
import { proofCaptions } from "./proof";

test("guests can browse and dismiss signup @phone", async ({ page }, info) => {
  const captions = proofCaptions(info);
  await page.route("**/api/public/preview", (route) => route.fulfill({ json: {
    people: [
      { id: "one", username: "ana", name: "Ana", city: "Berlin" },
      { id: "two", username: "bea", name: "Bea", city: "Berlin" },
      { id: "three", username: "cleo", name: "Cleo", city: "Berlin" },
    ],
    posts: [{ id: "post", username: "ana", text: "Coffee in Berlin", created_at: "2026-11-24T10:00:00Z" }],
  } }));
  await page.goto("/#people");
  await expect(page.getByRole("heading", { name: "SocialHub" })).toBeVisible();
  await expect(page.getByRole("dialog")).toHaveCount(0);
  await expect(page.getByRole("button", { name: "View Ana’s public profile" })).toBeVisible();
  expect(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBe(true);
  await page.screenshot({ path: info.outputPath("guest-people.png") });
  captions.endStep("Open People as a guest and browse public profile cards.");
  await page.getByRole("button", { name: "View Ana’s public profile" }).click();
  await expect(page.getByRole("dialog", { name: "Ana" })).toBeVisible();
  await page.keyboard.press("Escape");
  await page.getByRole("button", { name: "Sign up", exact: true }).click();
  await expect(page.getByRole("form", { name: "Sign up" })).toBeVisible();
  captions.endStep("Open signup only after choosing the banner button.");
  await page.getByRole("dialog", { name: "SocialHub account" }).getByRole("button", { name: "Close" }).click();
  await expect(page.getByRole("dialog")).toHaveCount(0);
  await page.getByRole("navigation", { name: "Main navigation" }).getByRole("link", { name: "Posts" }).click();
  await expect(page.getByText("Coffee in Berlin")).toBeVisible();
  captions.endStep("Close signup and keep browsing recent public posts.");
  await captions.save();
});
