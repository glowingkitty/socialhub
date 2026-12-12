import { expect } from "@playwright/test";

export default async function steps(page, { caption, checkpoint }) {
  await page.goto(new URL("/dev/preview/PostCard?chrome=0&variant=sharedHistory", page.url()).href);
  await page.getByRole("button", { name: "Post options" }).click();
  await expect(page.getByRole("menuitem")).toHaveText("Edit history");
  await page.getByRole("menuitem", { name: "Edit history" }).click();
  const dialog = page.getByRole("dialog", { name: "Edit history" });
  await expect(dialog.getByRole("listitem")).toHaveCount(2);
  await expect(page.locator(".focus-menu-list")).toHaveCount(0);
  caption("The private share link opens earlier versions of this post.");
  await checkpoint("history");
}
