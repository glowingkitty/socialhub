import { expect, test } from "@playwright/test";

test("the chat card opens only recovery-key setup and can be dismissed", async ({ page }) => {
  await page.goto("/dev/preview/AccountProtection?chrome=0");
  const card = page.getByRole("region", { name: "Protect your chat history" });
  await expect(card).toBeVisible();
  expect(await card.evaluate((element) => {
    const rect = element.getBoundingClientRect();
    return rect.left >= 0 && rect.right <= innerWidth && rect.height <= innerHeight;
  })).toBe(true);
  await card.getByRole("button", { name: "Set up recovery key" }).click();
  const setup = page.getByRole("dialog", { name: "Protect your chat history" });
  await expect(setup).toBeVisible();
  await expect(setup.getByRole("button", { name: /passkey/i })).toHaveCount(0);

  await page.goto("/dev/preview/AccountProtection?chrome=0");
  await card.getByRole("button", { name: "Not now" }).click();
  await expect(card).toHaveCount(0);
});
