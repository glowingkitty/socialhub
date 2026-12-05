import { expect } from "@playwright/test";

// The composer's plan quota line, and a press below the open composer landing on what was pressed
// (the latest own post's row).
export default async function composerQuotaPress(page, { caption, checkpoint }) {
  const composer = page.getByRole("form", { name: "Create a post" });
  const field = composer.getByRole("textbox", { name: "Your post" });
  await field.click();
  await expect(composer).toHaveAttribute("data-expanded", "true");
  await field.pressSequentially("Fixed the bike lights in the workshop today.", { delay: 35 });
  const quota = composer.locator("[data-quota]");
  if (await quota.count()) {
    await expect(quota).toBeVisible();
    caption("The composer shows how many posts are left on the plan.");
  } else {
    caption("The open composer.");
  }
  await checkpoint("quota");
  await page.waitForTimeout(900);
  await field.fill("");
  // Right below the composer: the latest own post's row; the press opens that post.
  const row = page.locator("#main-content .latest-own-row");
  await row.scrollIntoViewIfNeeded();
  await row.click();
  await expect(page.getByRole("dialog", { name: "Your latest post" })).toBeVisible();
  await expect(composer).not.toHaveAttribute("data-expanded", "true");
  caption("Pressing your latest post below the open composer opens it; the composer closes after the press.");
  await checkpoint("press");
  await page.waitForTimeout(1200);
}
