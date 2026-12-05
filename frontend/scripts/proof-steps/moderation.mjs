import { expect } from "@playwright/test";

// Reporting a post (the answer at once, human review), editing an own public post (a blocked edit
// with its statement of reasons), comments with a plain link, and the paid partnership label
// (fixture demo; lib/demo-moderation.ts stands in for the server's check).
export default async function moderation(page, { caption, checkpoint }) {
  // Make the sample public post with comments the newest own post ("Your latest post").
  // Liking a post twice saves the demo state first.
  const like = page.locator('#main-content [data-post-id="craft-night"] [data-post-action="like"]');
  await like.click();
  await like.click();
  await page.evaluate(() => {
    const key = "socialhub-ui-demo-v1";
    const state = JSON.parse(localStorage.getItem(key));
    const post = state.posts.find((entry) => entry.id === "demo-post-school-of-sardines");
    post.createdAt = new Date().toISOString();
    localStorage.setItem(key, JSON.stringify(state));
  });
  await page.reload();
  await expect(page.locator("#main-content [data-pinned-post]")).toContainText("sardine");
  const more = page.getByRole("button", { name: "Show more posts" });
  const card = page.locator('[data-post-id="drawing"]').first();
  while (!(await card.count()) && (await more.count())) await more.click();
  await card.scrollIntoViewIfNeeded();
  await card.getByRole("button", { name: "Post options" }).click();
  await page.getByRole("menuitem", { name: "Report post" }).click();
  const sheet = page.getByRole("dialog", { name: "Report post" });
  caption("Report post opens a short sheet: picking a category sends the report.");
  await checkpoint("report-categories");
  await page.waitForTimeout(700);
  await sheet.getByRole("button", { name: "Harassment" }).click();
  await expect(sheet.getByRole("heading", { name: "This post doesn’t break the community guidelines" })).toBeVisible();
  caption("The answer comes within seconds, with Hide, Block and Request human review.");
  await page.waitForTimeout(600);
  await sheet.getByRole("button", { name: "Request human review" }).click();
  await expect(sheet.getByText("Sent. A person will look at it and decide.")).toBeVisible();
  await checkpoint("report-answer");
  await page.waitForTimeout(900);
  await sheet.getByRole("button", { name: "Done" }).click();

  // A photo post opens in the viewer from its row: its full card with Post options is on the own
  // profile's Posts tab.
  const own = new URL(page.url());
  own.pathname = "/profile/own/posts/demo-post-school-of-sardines";
  own.searchParams.set("comments", "0");
  own.hash = "posts";
  await page.goto(own.href);
  const pin = page.getByRole("region", { name: "Profile details" }).locator('[data-own-post-target][data-post-id="demo-post-school-of-sardines"]');
  await pin.scrollIntoViewIfNeeded();
  await pin.getByRole("button", { name: "Post options" }).click();
  await page.getByRole("menuitem", { name: "Mark as paid partnership" }).click();
  await expect(pin.locator("[data-paid-partnership]")).toBeVisible();
  caption("The author marks the post as a paid partnership: a small label under the author.");
  await page.waitForTimeout(700);
  await pin.getByRole("button", { name: "Post options" }).click();
  await page.getByRole("menuitem", { name: "Edit post" }).click();
  const dialog = page.getByRole("dialog", { name: "Edit post" });
  await dialog.getByRole("textbox", { name: "Post text" }).fill("Buy now: limited offer on sardines!");
  await dialog.getByRole("button", { name: "Save" }).click();
  await expect(dialog.getByRole("region", { name: "Why this happened" })).toBeVisible();
  caption("A public edit is checked first; blocked, the old version stays and the statement of reasons explains why.");
  await checkpoint("edit-blocked");
  await page.waitForTimeout(1200);
  await dialog.getByRole("textbox", { name: "Post text" }).fill("Sardines with lemon and parsley tonight.");
  await dialog.getByRole("button", { name: "Save" }).click();
  await expect(pin.locator("[data-edited]")).toBeVisible();
  caption("Saved: the post shows an “edited” mark next to the time.");
  await pin.locator("header").scrollIntoViewIfNeeded();
  await page.waitForTimeout(500);
  await checkpoint("edited-label");
  await pin.locator('[data-post-action="comments"]').click();
  const comments = pin.getByRole("region", { name: "Comments" });
  await expect(comments).toBeVisible();
  await page.waitForTimeout(800);
  await comments.scrollIntoViewIfNeeded();
  await page.waitForTimeout(400);
  caption("Links from people who haven’t met the author stay plain text; the author can delete any comment.");
  await checkpoint("edited-comments");
  await page.waitForTimeout(1200);
}
