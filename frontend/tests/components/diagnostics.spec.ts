import { expect, test } from "@playwright/test";

test("bare report preview keeps the review behind an explicit action", async ({ page }) => {
  await page.goto("/dev/preview/Diagnostics?chrome=0");
  const description = page.getByRole("textbox", { name: "Describe the problem" });
  await expect(page.getByRole("button", { name: "Review report" })).toBeDisabled();
  await description.fill("Synthetic call report");
  const review = page.getByRole("button", { name: "Review report" });
  await review.focus();
  await review.press("Enter");
  await expect(page.getByText("Synthetic call report", { exact: true })).toBeVisible();
  await expect(page.getByRole("button", { name: "Send report" })).toBeVisible();
  const viewport = page.viewportSize()!;
  const bounds = await page.getByRole("button", { name: "Send report" }).boundingBox();
  expect(bounds!.x + bounds!.width).toBeLessThanOrEqual(viewport.width);
  await page.getByRole("button", { name: "Edit report" }).click();
  await expect(description).toHaveValue("Synthetic call report");
});
