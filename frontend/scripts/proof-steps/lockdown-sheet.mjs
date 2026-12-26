import { expect } from "@playwright/test";

// The lockdown sheet opened by "I'd rather not" (docs/specs/lockdown.md LD-1).
export default async function (page, { caption, checkpoint }) {
  await expect(page.getByRole("dialog", { name: "Lockdown mode" })).toBeVisible({ timeout: 60_000 });
  caption("I'd rather not opens the lockdown sheet.");
  await checkpoint("sheet");
  await page.waitForTimeout(1800);
}
