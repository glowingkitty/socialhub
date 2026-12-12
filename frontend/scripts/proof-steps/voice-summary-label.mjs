import { expect } from "@playwright/test";

export default async (page, { checkpoint }) => {
  const summary = page.getByRole("heading", { name: "AI summary" });
  await expect(summary.locator("svg")).toBeVisible();
  const full = page.getByRole("button", { name: "Show full message" });
  await expect(full).toBeVisible();
  await checkpoint("summary");
  await page.waitForTimeout(1_200);

  await full.click();
  const back = page.getByRole("button", { name: "Show summary" });
  await expect(back).toHaveAttribute("aria-expanded", "true");
  await expect(summary).toHaveCount(0);
  await expect(page.getByText(/key with the caretaker/i)).toBeVisible();
  await checkpoint("full-message");
  await page.waitForTimeout(1_200);

  await back.click();
  await expect(summary).toBeVisible();
  await page.waitForTimeout(700);

  const fallback = new URL(page.url());
  fallback.searchParams.set("variant", fallback.pathname.endsWith("/ChatFiles") ? "long" : "fullText");
  await page.goto(fallback.href);
  await expect(page.getByText(/key with the caretaker/i)).toBeVisible();
  await expect(full).toHaveCount(0);
  await checkpoint("no-model");
  await page.waitForTimeout(1_200);
};
