import { expect, test } from "@playwright/test";
import { account, signUp } from "./backend";

test("the TestFlight invitation remains reachable after signing in @phone", async ({ page }, info) => {
  await signUp(page, account("beta"));
  await page.goto("/people");
  await expect(page.locator("html[data-signed-in]")).toHaveCount(1);

  const link = page.getByRole("link", { name: /SocialHub Preview.*Try the iPhone beta/ });
  await expect(link).toBeVisible();
  await expect(link).toHaveAttribute("href", "https://testflight.apple.com/join/fhNxjpA7");
  await page.screenshot({ path: info.outputPath("signed-in-testflight.png") });
});
