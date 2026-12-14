import { expect } from "@playwright/test";

// Paid plans (docs/specs/subscriptions.md): a Free account taps Post, the upgrade sheet explains
// Plus with a monthly/yearly choice; then Settings → Billing with usage and the four tiers.
export default async function (page, { caption, checkpoint }) {
  const url = new URL(page.url());
  url.searchParams.set("demo-plan", "free");
  url.hash = "posts";
  await page.goto(url.href);
  const main = page.locator("#main-content");
  const form = main.getByRole("form", { name: "Create a post" });
  await form.getByRole("textbox", { name: "Your post", exact: true }).fill("My first post");
  caption("A Free account writes a public post.");
  await page.waitForTimeout(1200);
  await form.getByRole("button", { name: "Post", exact: true }).click();
  const sheet = page.getByRole("dialog", { name: "Posting needs a subscription" });
  await expect(sheet).toBeVisible();
  caption("Post opens the upgrade sheet: publishing is part of every plan; Plus is recommended.");
  await checkpoint("upgrade-sheet");
  await page.waitForTimeout(2200);
  const pro = sheet.getByRole("radio", { name: /^Pro/ });
  await pro.click();
  await expect(pro).toHaveAttribute("aria-checked", "true");
  await page.waitForTimeout(400); // let the selection's colour transition finish before the still
  caption("Pro for lots of photos and video, Max for creators and organisers.");
  await checkpoint("upgrade-sheet-pro");
  await page.waitForTimeout(1800);
  await sheet.getByRole("radio", { name: /Yearly/ }).click();
  await page.waitForTimeout(400);
  caption("Yearly: two months free on every plan.");
  await checkpoint("upgrade-sheet-yearly");
  await page.waitForTimeout(1800);
  await sheet.getByRole("button", { name: "Close" }).click();
  await expect(sheet).toBeHidden();
  caption("Closing keeps the draft.");
  await page.waitForTimeout(1200);

  const plus = new URL(page.url());
  plus.searchParams.delete("demo-plan");
  await page.goto(plus.href);
  const menu = page.getByRole("dialog", { name: "Settings" });
  const opener = page.locator('button[aria-label="Open menu"]:visible,button[aria-label="Open settings"]:visible');
  await expect(async () => {
    if (!(await menu.isVisible())) await opener.first().click();
    await expect(menu).toBeVisible({ timeout: 2_000 });
  }).toPass({ timeout: 15_000 });
  await menu.getByRole("button", { name: "Billing", exact: true }).click();
  await expect(menu.getByRole("heading", { name: "Used this month" })).toBeVisible();
  caption("Settings → Billing: the plan, this month's usage and the limits.");
  await checkpoint("billing");
  await page.waitForTimeout(2000);
  await menu.locator('[data-tier="max"]').scrollIntoViewIfNeeded();
  caption("Plus, Pro and Max with monthly and yearly prices.");
  await checkpoint("billing-tiers");
  await page.waitForTimeout(1800);
}
