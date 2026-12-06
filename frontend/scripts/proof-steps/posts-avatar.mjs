import { expect } from "@playwright/test";

// Posts (owner, 6 Dec 2026): a post author's picture opens their profile on its Posts tab; the
// rest of the latest-post row still opens the post. Starts on /#posts.
export default async function steps(page, { caption, checkpoint }) {
  const posts = async () => { await page.goto(new URL("/#posts", page.url()).href); await page.waitForTimeout(600); };
  const profile = page.getByRole("region", { name: "Profile details" });
  const row = page.locator("#main-content .latest-own-row");

  caption("Tap the picture in “Your latest post”: your profile opens on its Posts tab.");
  await expect(row).toBeVisible();
  await checkpoint("feed");
  await row.getByRole("button", { name: "Open your profile" }).click();
  await expect(profile.getByRole("tab", { name: "Posts", exact: true })).toHaveAttribute("aria-selected", "true");
  await page.waitForTimeout(900);
  await checkpoint("own-profile-posts");

  await posts();
  caption("Tap the post’s text instead: the post opens.");
  const media = await row.getAttribute("data-has-media");
  await row.locator(".latest-own-text").click();
  const opened = page.getByRole("dialog", { name: media ? "Fullscreen post media" : "Your latest post" });
  await expect(opened).toBeVisible();
  await page.waitForTimeout(900);
  await checkpoint("post-open");
  await page.keyboard.press("Escape");

  await posts();
  caption("In the feed, Marco’s picture opens Marco’s profile on its Posts tab.");
  const card = page.locator('#main-content [data-post-id="craft-night"]');
  await card.scrollIntoViewIfNeeded();
  await card.getByRole("button", { name: "Open Marco’s profile" }).click();
  await expect(profile.getByRole("tab", { name: "Posts", exact: true })).toHaveAttribute("aria-selected", "true");
  await page.waitForTimeout(900);
  await checkpoint("author-profile-posts");
}
