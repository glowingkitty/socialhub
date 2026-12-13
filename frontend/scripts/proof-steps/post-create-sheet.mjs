import { expect } from "@playwright/test";
import { documentFiles } from "../../tests/fixtures/document-attachments.mjs";

export default async function postCreateSheet(page, { caption, checkpoint }) {
  const form = page.getByRole("form", { name: "Create a post" });
  const field = form.getByRole("textbox", { name: "Your post" });
  await expect(field).toBeVisible();
  caption("Start a draft and add a document in the inline composer.");
  await field.pressSequentially("Workshop plans", { delay: 50 });
  await form.locator("input[data-post-attachment]").setInputFiles(documentFiles[0]);
  await expect(form.getByAltText("Photo preview")).toBeVisible();
  await checkpoint("inline");

  caption("The Posts plus opens the same draft and attachment in a bottom sheet.");
  await page.getByRole("button", { name: "Create post", exact: true }).click();
  const sheet = page.getByRole("dialog", { name: "Create post", exact: true });
  await expect(sheet.getByRole("form", { name: "Create a post" })).toBeVisible();
  await expect(field).toHaveValue("Workshop plans");
  await expect(form.getByAltText("Photo preview")).toBeVisible();
  await field.press("End");
  await field.pressSequentially(" for Saturday", { delay: 50 });
  await checkpoint("sheet");

  caption("Closing the sheet returns the updated draft and attachment to the feed.");
  await sheet.getByRole("button", { name: "Close new item" }).click();
  await expect(sheet).toHaveCount(0);
  await expect(field).toHaveValue("Workshop plans for Saturday");
  await expect(form.getByAltText("Photo preview")).toBeVisible();
  await checkpoint("returned");
}
