// Priority report reasons (owner decision 6 Dec 2026, fix 7; docs/specs/removal-requests.md):
// the profile report dialog lists intimate-image abuse, sextortion, fake images, impersonation and
// child safety; a post report has no impersonation; the post report sheet sends a priority reason
// to a person.
import { expect } from "@playwright/test";

export default async function steps(page, { caption, checkpoint, width }) {
  const open = (component, variant) =>
    page.goto(new URL(`/dev/preview/${component}?chrome=0&palette=terracotta&width=${width}${variant ? `&variant=${variant}` : ""}`, page.url()).href);

  await open("ReportDialog", "profile");
  const profile = page.getByRole("dialog", { name: "Report profile" });
  await expect(profile).toBeVisible();
  caption("Reporting a profile: the priority reasons, impersonation included");
  await page.waitForTimeout(1400);
  await checkpoint?.("profile-reasons");
  await profile.getByRole("radio", { name: "Threatening to share intimate images (sextortion)" }).check();
  await page.waitForTimeout(1000);
  await checkpoint?.("sextortion-picked");

  await open("ReportDialog");
  const post = page.getByRole("dialog", { name: "Report post" });
  await expect(post.getByRole("radio", { name: "Intimate image shared without consent" })).toBeVisible();
  caption("A post: the same reasons without impersonation");
  await page.waitForTimeout(1400);
  await checkpoint?.("post-reasons");

  await open("ReportSheet", "review");
  const sheet = page.getByRole("dialog", { name: "Report post" });
  await expect(sheet).toBeVisible();
  caption("The post report sheet");
  await page.waitForTimeout(1200);
  await checkpoint?.("sheet");
  await sheet.getByRole("button", { name: "Intimate image shared without consent" }).click();
  await expect(sheet.getByRole("heading", { name: "We’ll have a person look at it" })).toBeVisible();
  caption("A priority reason always goes to a person first");
  await page.waitForTimeout(1500);
  await checkpoint?.("sheet-review");
}
