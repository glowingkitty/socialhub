import { expect } from "@playwright/test";

export default async function steps(page, { caption }) {
  await expect(page.locator("html")).toHaveAttribute("data-media", "none");
  const bare = new URL(page.url()).pathname.startsWith("/dev/preview/");
  if (bare) {
    await expect(page.locator("[data-preview-ready=true]")).toBeAttached();
    await expect(page.locator(".preview-toolbar")).toHaveCount(0);
  } else {
    const avatar = page.locator(".profile-card img.portrait").first();
    await expect(avatar).toBeVisible();
    expect(decodeURIComponent(await avatar.getAttribute("src"))).toContain('data-placeholder="avatar"');
    caption("People cards use initials on gradients.");
    await page.waitForTimeout(1200);

    await page.getByRole("link", { name: "Events", exact: true }).click();
    const event = page.locator(".gathering .thumbnail").first();
    await expect(event).toBeVisible();
    expect(decodeURIComponent(await event.getAttribute("src"))).toContain('data-placeholder="image"');
    caption("Event cards keep their shape with a patterned image.");
    await page.waitForTimeout(1200);
    await page.getByRole("link", { name: "Posts", exact: true }).click();
  }

  const open = page.getByRole("button", { name: "Open video fullscreen", exact: true }).first();
  await open.scrollIntoViewIfNeeded();
  await expect(open.locator("[data-media-placeholder=video]")).toBeVisible();
  await expect(page.locator("video")).toHaveCount(0);
  caption("The video post keeps its preview and play symbol.");
  await page.waitForTimeout(1200);
  await open.click();

  const viewer = page.getByRole("dialog", { name: "Fullscreen post media", exact: true });
  await expect(viewer.locator("[data-media-placeholder=video]")).toBeVisible();
  await expect(viewer.getByRole("button", { name: "Unmute video" })).toHaveCount(0);
  caption("The fullscreen viewer opens on the generated placeholder.");
  await page.waitForTimeout(1400);
}
