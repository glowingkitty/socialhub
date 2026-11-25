import { expect } from "@playwright/test";

export default async function discovery(page, { caption }) {
  const main = page.locator("#main-content");
  const composer = main.getByRole("form", { name: "Create a post" });
  const field = composer.getByRole("textbox", { name: "Your post" });
  const plus = page.locator(".app-shell > .add-fab");
  await expect(composer).toBeVisible();
  await expect(main.locator("[data-author-id=me]")).toHaveCount(0);
  caption("Posts shows other people’s posts and a compact composer.");
  await page.waitForTimeout(1500);
  await plus.click();
  await expect(field).toBeFocused();
  await field.pressSequentially("I’ll bring a spare lamp to the repair meetup.", { delay: 32 });
  await composer.getByText("Post options", { exact: true }).click();
  await expect(composer.getByRole("combobox", { name: "Share with" })).toBeVisible();
  caption("The plus focuses the same composer, with audience, location and media options.");
  await page.waitForTimeout(1650);
  await composer.getByText("Post options", { exact: true }).click();
  await composer.getByRole("button", { name: "Share post" }).click();
  const profile = page.getByRole("region", { name: "Profile details" });
  const published = profile.locator("[data-own-post-target]");
  await expect(published).toContainText("I’ll bring a spare lamp");
  await expect(published).toHaveAttribute("data-post-highlight", "true");
  await expect(published).toBeInViewport();
  caption("Publishing opens the exact post in your own profile and highlights it.");
  await page.waitForTimeout(1600);
  await page.goBack();
  await expect(field).toBeVisible();
  await main.getByRole("link", { name: "Lena commented on your post" }).click();
  await expect(published.getByText(/I’ll bring my lamp/)).toBeVisible();
  caption("The comment notification opens the matching post with its comments visible.");
  await page.waitForTimeout(1750);
}
