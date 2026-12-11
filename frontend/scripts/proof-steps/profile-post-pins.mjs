import { expect } from "@playwright/test";

export default async function steps(page, { caption, checkpoint }) {
  await page.goto(new URL("/profile", page.url()).href);
  await page.getByRole("tab", { name: "Posts", exact: true }).click();
  const post = page.locator('[data-post-id="my-workbench-update"]');
  await post.getByRole("button", { name: "Post options" }).click();
  await page.getByRole("menuitem", { name: "Pin to profile" }).click();
  const pinned = page.getByRole("region", { name: "Pinned posts" });
  await expect(pinned.locator(post)).toBeVisible();
  await expect(post).toHaveCount(1);
  caption("The selected post moves to the top of the profile.");
  await pinned.evaluate((section) => section.scrollIntoView({ block: "center" }));
  await expect(page.getByText("Pinned to your profile.", { exact: true })).toBeHidden();
  await checkpoint("pinned");
}
