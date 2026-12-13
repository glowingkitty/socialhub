import { expect, test } from "@playwright/test";

test("community review shows the disclosure and requires acknowledgment before saving cloud settings", async ({ page }) => {
  await page.goto("/dev/preview/CommunityReviewSettings?chrome=0");
  await expect(page.getByRole("radio", { name: "On-device only" })).toBeChecked();
  await page.getByRole("radio", { name: "Off", exact: true }).check();
  await expect(page.getByRole("status")).toContainText("Harmful media");
  await page.getByRole("radio", { name: "Cloud review" }).check();
  await expect(page.getByRole("status")).toContainText("no longer fully end-to-end private");
  await page.getByRole("radio", { name: "Images and text posts" }).check();
  await page.getByRole("textbox", { name: "Rules for cloud review" }).fill("Keep posts relevant to the workshop.");
  await expect(page.getByRole("button", { name: "Save" })).toBeDisabled();
  await page.getByRole("checkbox", { name: "I understand and accept cloud review" }).check();
  await expect(page.getByRole("button", { name: "Save" })).toBeEnabled();
  await expect(page.getByRole("status")).toContainText("Images and text posts");
});
