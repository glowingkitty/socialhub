import { expect } from "@playwright/test";
import { generatedPostPhoto } from "./posts-discovery.mjs";

export default async function (page, { checkpoint, caption }) {
  const photo = await generatedPostPhoto(page);
  await page.route("**/public/posts/guest-1/media/**", route => route.fulfill({ contentType: photo.mimeType, body: photo.buffer }));
  await page.reload();
  await expect(page.locator('[data-group="city:berlin"]').getByRole("heading", { name: "Berlin", exact: true })).toBeVisible();
  const post = page.locator('[data-post-id="guest-1"]');
  await expect(post.getByRole("link", { name: "Mastodon" })).toBeVisible();
  await expect(post.getByRole("button", { name: "Open photo fullscreen" })).toBeVisible();
  await checkpoint("public-heading");
  caption("The public feed shows the location heading, audience and cross-post link.");
  await post.getByRole("button", { name: "Show Berlin on the map" }).focus();
  await page.keyboard.press("Enter");
  const pin = page.getByRole("region", { name: "Map of posts" }).locator(".focused-post-marker");
  await expect(pin).toBeInViewport();
  await page.locator(".map-wrap[data-component=SectionOverview]").evaluate(async (node) => {
    await Promise.allSettled(node.getAnimations({ subtree: true }).filter(animation => animation.effect?.getTiming().iterations !== Infinity).map(animation => animation.finished));
  });
  await checkpoint("public-pin");
  caption("Open the map from the post location and find its pin.");
  await pin.click();
  await expect(page.getByRole("dialog", { name: /Post/i }).getByText("Evening light over the stalls.")).toBeVisible();
  caption("Open the public post from its map pin.");
}
