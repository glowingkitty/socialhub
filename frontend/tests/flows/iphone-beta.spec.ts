import { expect, test } from "@playwright/test";

test("the People landing page shows the iPhone beta invitation", async ({ page }) => {
  await page.goto("/#people");
  const link = page.getByRole("link", { name: /SocialHub Preview.*Try the iPhone beta/ });
  await expect(link).toBeVisible();
  await expect(link).toHaveAttribute("href", "https://testflight.apple.com/join/fhNxjpA7");
});
