import { expect } from "@playwright/test";

export default async function steps(page, { caption, checkpoint }) {
  const composer = page.getByRole("form", { name: "Create a post" });
  const field = composer.getByRole("textbox", { name: "Your post" });
  await field.click();
  await field.pressSequentially("A draft that stays", { delay: 50 });
  await expect(composer).toHaveAttribute("data-expanded", "true");
  caption("Writing opens the composer.");
  await checkpoint("focused");
  await page.locator("#main-content article.post-card p").first().click();
  await expect(field).not.toBeFocused();
  await expect(composer).not.toHaveAttribute("data-expanded", "true");
  await expect(field).toHaveValue("A draft that stays");
  caption("A tap outside closes the input and keeps the draft.");
  await checkpoint("collapsed");
  await field.click();
  const scroll = page.locator("#main-content");
  const box = await scroll.boundingBox();
  await page.mouse.move(box.x + box.width / 2, Math.min(box.y + box.height, 844) - 120);
  await page.mouse.wheel(0, 1600);
  await expect(field).not.toBeFocused();
  await expect(composer).not.toHaveAttribute("data-expanded", "true");
  caption("Scrolling away also closes the input.");
}
