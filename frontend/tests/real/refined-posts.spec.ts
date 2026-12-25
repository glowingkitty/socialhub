import { expect, test } from "@playwright/test";
import { API_URL } from "../../playwright.real.config";
import { openLatestOwnPost } from "../latest-own-post";
import { account, signUp } from "./backend";

// The refined Posts with a real account (docs/ui/refined, `R2PostsB`, `PhComments`): what the demo can't show.
test("a real account can post to everyone from the box, and its comments carry their time", async ({ page }, info) => {
  test.setTimeout(180_000);
  await page.setViewportSize({ width: 390, height: 844 });
  await signUp(page, account("refinedposts"));
  await page.goto("/posts?design=refined&theme=dark");
  const box = page.getByRole("form", { name: "Create a post" });
  const audience = box.getByRole("group", { name: "Audience", exact: true });
  await expect(audience.getByRole("button")).toHaveCount(3);
  const everyone = audience.getByRole("button", { name: "Everyone", exact: true });
  await expect(everyone).toBeVisible();
  await page.screenshot({ path: info.outputPath("box-closed.png") });
  await everyone.click();
  await expect(everyone).toHaveAttribute("aria-pressed", "true");
  await page.screenshot({ path: info.outputPath("box-everyone.png") });

  await audience.getByRole("button").nth(1).click();
  await box.getByRole("textbox", { name: "Your post" }).fill("Tea at the workshop on Saturday.");
  await box.getByRole("button", { name: "Post", exact: true }).click();
  // The own post stands in the "Your latest post" row and opens from there.
  await expect(page.locator("#main-content .latest-own-row")).toContainText("Tea at the workshop on Saturday.", { timeout: 30_000 });
  const card = await openLatestOwnPost(page);
  await card.locator('[data-post-action="comments"]').click();
  await page.getByRole("textbox", { name: "Add a comment" }).fill("I bring the cups.");
  const sent = page.waitForResponse((r) => r.url() === API_URL + "/posts" && r.request().method() === "POST");
  await page.getByRole("button", { name: "Post comment" }).click();
  expect((await sent).ok()).toBeTruthy();
  await expect(page.locator(".comment", { hasText: "I bring the cups." }).locator("time")).toBeVisible({ timeout: 30_000 });
  await page.screenshot({ path: info.outputPath("comments.png") });
});
