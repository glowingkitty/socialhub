import { expect } from "@playwright/test";

export default async function steps(page, { caption, checkpoint }) {
  const post = page.locator('#main-content [data-post-id="craft-night"]');
  const sheet = page.getByRole("dialog", { name: "Report post" });
  async function openReport() {
    await post.scrollIntoViewIfNeeded();
    await post.getByRole("button", { name: "Post options" }).click();
    await page.getByRole("menuitem", { name: "Report post" }).click();
  }
  await openReport();
  await sheet.getByRole("button", { name: "Spam or ads" }).click();
  const reportedAt = sheet.locator("time");
  await expect(reportedAt).toBeVisible();
  const timestamp = await reportedAt.getAttribute("datetime");
  caption("The report result shows when it was sent.");
  await checkpoint("first-report");
  await sheet.getByRole("button", { name: "Done" }).click();
  await openReport();
  await expect(reportedAt).toHaveAttribute("datetime", timestamp);
  await expect(sheet.locator(".report-sheet-category")).toHaveCount(0);
  await expect(sheet.getByRole("button", { name: "Hide this post" })).toBeInViewport({ ratio: 1 });
  caption("Reopening the report shows the original result, with options to hide or block.");
  await checkpoint("receipt");
}
