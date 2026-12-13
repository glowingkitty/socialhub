import { expect, test } from "@playwright/test";

test("the next post remembers the audience after reopening the app", async ({ page }) => {
  await page.goto("/#posts");
  const composer = page.getByRole("form", { name: "Create a post" });
  const audience = composer.getByRole("button", { name: /^Audience:/ });
  await audience.click();
  const picker = page.getByRole("dialog", { name: "Choose audience" });
  await picker.getByRole("button", { name: "Close friends", exact: true }).click();
  await expect(audience).toHaveAccessibleName(/Close friends/);
  await page.reload();
  await expect(audience).toHaveAccessibleName(/Close friends/);

  await audience.click();
  await picker.getByRole("button", { name: "People I’ve met", exact: true }).click();
  await expect(picker).toHaveCount(0);
  await page.reload();
  await expect(audience).toHaveAccessibleName("Audience: Met");
});
