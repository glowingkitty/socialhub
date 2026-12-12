import { expect } from "@playwright/test";

export default async function (page, { checkpoint, caption }) {
  const section = page.locator("[data-post-composer], .composer-wrap").first();
  const field = section.getByRole("textbox").first();
  const add = section.getByRole("button", { name: "Add", exact: true });
  const close = section.getByRole("button", { name: "Close", exact: true });
  const isPost = await section.getAttribute("data-post-composer") !== null;
  await expect(field).toBeVisible();
  await checkpoint("empty");
  await add.click();
  const strip = section.locator(".composer-action-strip");
  await expect(strip.getByRole("button").first()).toBeInViewport();
  await page.waitForTimeout(300);
  caption("The plus rotates into a close button and the round actions slide into the same row.");
  await checkpoint("actions");
  const schedule = strip.getByRole("button", { name: isPost ? "Scheduled posts" : "Scheduled messages" });
  await schedule.scrollIntoViewIfNeeded();
  await expect(close).toBeInViewport();
  await schedule.click();
  await expect(page.getByRole("region", { name: isPost ? "Scheduled posts" : "Scheduled messages" })).toBeVisible();
  await expect(page.getByRole("dialog")).toHaveCount(0);
  caption("Scheduled items open inside the composer.");
  await checkpoint("schedule");
  await page.getByRole("region", { name: isPost ? "Scheduled posts" : "Scheduled messages" })
    .getByRole("button", { name: "Close", exact: true }).click();
  await field.fill(isPost ? "A draft for the garden" : "Meet in the garden?");
  await expect(section.getByRole("button", { name: isPost ? "Post" : "Send", exact: true })).toBeVisible();
  caption("The accent button appears when the draft has content.");
  await checkpoint("draft");
  await page.waitForTimeout(600);
}
