import { expect } from "@playwright/test";

export default async function steps(page, { caption, checkpoint }) {
  const author = page.locator('article.post-card button.author').filter({ hasText: "Lena" }).first();
  await expect(author).toBeVisible();
  caption("Tap the author’s name on a post to open their profile.");
  await author.click();
  const header = page.locator(".profile-page .profile-header");
  await expect(header.getByRole("heading", { name: "Lena" })).toBeVisible();
  await expect(header.locator(".header-bg .background-image")).toHaveAttribute("data-loaded", "true");
  await expect.poll(() => header.locator("img.portrait").evaluate(image => image.naturalWidth)).toBeGreaterThan(0);
  caption("The profile opens with the author’s picture and background.");
  await checkpoint("profile-header");
  await page.waitForTimeout(650);
  const post = page.locator(".profile-posts-content .post-grid-tile, .profile-posts-content .post-card").first();
  await post.scrollIntoViewIfNeeded();
  await expect(post).toBeVisible();
  caption("The Posts tab shows the author’s posts.");
  await checkpoint("author-posts");
}
