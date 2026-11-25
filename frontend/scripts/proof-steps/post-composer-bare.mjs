import { expect } from "@playwright/test";
import { generatedPostPhoto } from "./posts-discovery.mjs";

export default async function composerPreview(page, { caption }) {
  const form = page.getByRole("form", { name: "Create a post" });
  await expect(page.locator(".preview-toolbar")).toHaveCount(0);
  await expect(form.getByRole("button", { name: "Post", exact: true })).toBeDisabled();
  caption("The composer starts with a compact text field and icon controls.");
  await page.waitForTimeout(750);
  await form.getByRole("textbox").focus();
  const audience = form.getByRole("button", { name: "Audience: Met" });
  await audience.press("Enter");
  await form.getByRole("button", { name: "Close friends", exact: true }).press("Enter");
  await expect(form.getByRole("button", { name: "Audience: Close friends" })).toBeVisible();
  caption("Choose Close friends with the keyboard.");
  await page.waitForTimeout(750);
  const picker = page.waitForEvent("filechooser");
  await form.getByRole("button", { name: "Add photos or a video" }).click();
  await (await picker).setFiles(await generatedPostPhoto(page));
  await expect(form.getByAltText("Photo preview")).toBeVisible();
  await expect(form.getByRole("button", { name: "Post", exact: true })).toBeEnabled();
  caption("The local preview enables posting a photo without a caption.");
  await page.waitForTimeout(900);
}
