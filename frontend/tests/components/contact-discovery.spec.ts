import { expect, test } from "@playwright/test";

test("discovery is off by default and can be turned on or off", async ({ page }) => {
  await page.goto("/dev/preview/ContactDiscoveryConsent?chrome=0");
  const consent = page.getByRole("checkbox", { name: "Let people who have my handle/number find me" });
  await expect(consent).not.toBeChecked();
  await consent.focus();
  await page.keyboard.press("Space");
  await expect(consent).toBeChecked();
  await consent.uncheck();
  await expect(consent).not.toBeChecked();
  expect(await page.locator("body").evaluate((body) => body.scrollWidth)).toBeLessThanOrEqual(page.viewportSize()!.width);
});

test("consent reverts when saving fails", async ({ page }) => {
  await page.goto("/dev/preview/ContactDiscoveryConsent?chrome=0&variant=failed");
  const consent = page.getByRole("checkbox");
  await consent.click();
  await expect(page.getByRole("alert")).toBeVisible();
  await expect(consent).not.toBeChecked();
});

test("a local match offers Connect and can retry a failed action", async ({ page }) => {
  await page.goto("/dev/preview/ContactDiscoveryMatch?chrome=0&variant=failed");
  await expect(page.getByRole("status").filter({ hasText: "Anna is now on SocialHub" })).toBeVisible();
  const connect = page.getByRole("button", { name: "Connect", exact: true });
  await connect.click();
  await expect(page.getByRole("alert")).toBeVisible();
  await expect(connect).toBeEnabled();
});
