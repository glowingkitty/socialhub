import { expect } from "@playwright/test";

// Face photo step (docs/specs/lockdown.md LD-1): copy, "How we protect it", the quiet way out.
export default async function (page, { caption, checkpoint }) {
  await expect(page.getByRole("heading", { name: "Add a photo of your face" })).toBeVisible({ timeout: 60_000 });
  caption("The private step asks for a photo of your face.");
  await checkpoint("face-step");
  await page.waitForTimeout(1200);
  await page.getByTestId("face-protect-link").click();
  caption("How we protect it: checked on the device, then uploaded end-to-end encrypted.");
  await checkpoint("face-protect");
  await page.waitForTimeout(1600);
}
