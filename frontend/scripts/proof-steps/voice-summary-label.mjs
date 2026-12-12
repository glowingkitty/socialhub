import { expect } from "@playwright/test";

export default async (page, { caption, checkpoint }) => {
  const summary = page.getByRole("heading", { name: "AI summary" });
  await expect(summary.locator("svg")).toBeVisible();
  await expect(page.getByText("Setup starts at five.")).toBeVisible();
  caption("The sparkle identifies the supplied AI summary above the transcript.");
  await checkpoint("summary");
  await page.waitForTimeout(1_500); // Keep the summary on screen long enough to read.
  await page.getByRole("button", { name: "Show more" }).click();
  await expect(page.getByRole("button", { name: "Show less" })).toHaveAttribute("aria-expanded", "true");
  await expect(summary).toBeVisible();
  caption("Opening the full transcript keeps the AI summary in place.");
  await checkpoint("expanded");
  await page.waitForTimeout(1_500);
};
