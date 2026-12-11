import { expect } from "@playwright/test";

export default async function steps(page, { caption, checkpoint }) {
  for (const [variant, message] of [
    ["expired", "Posts can only be edited for 12 hours."],
    ["engagementLocked", "Editing closes after 5 likes or 3 comments."],
    ["meaningChanged", "Public edits must keep the original meaning."],
  ]) {
    await page.goto(new URL(`/dev/preview/PostEditDialog?chrome=0&variant=${variant}`, page.url()).href);
    const dialog = page.getByRole("dialog", { name: "Edit post" });
    await dialog.getByRole("textbox", { name: "Post text" }).fill("Meet for tea on Sunday.");
    await dialog.getByRole("button", { name: "Save" }).click();
    await expect(dialog.getByRole("alert")).toHaveText(message);
    caption(message);
    await checkpoint(variant.replace(/[A-Z]/g, (letter) => "-" + letter.toLowerCase()));
  }
}
