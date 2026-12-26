import { expect } from "@playwright/test";

// Settings > Privacy > Lockdown mode (docs/specs/lockdown.md LD-3).
export default async function (page, { caption, checkpoint }) {
  const opener = page.locator('button[aria-label="Open menu"]:visible,button[aria-label="Open settings"]:visible');
  await expect(opener.first()).toBeVisible({ timeout: 60_000 });
  await opener.first().click();
  const menu = page.getByRole("dialog", { name: "Settings" });
  await menu.getByRole("button", { name: "Privacy", exact: true }).click();
  const toggle = menu.getByTestId("lockdown-setting");
  await expect(toggle).toBeVisible();
  await page.waitForTimeout(900);
  caption("Settings, Privacy: Lockdown mode comes first.");
  await checkpoint("settings");
  await page.waitForTimeout(1200);
  await toggle.click();
  await page.getByRole("dialog", { name: "Lockdown mode" }).getByRole("button", { name: "Turn on" }).click();
  await expect(page.getByRole("dialog", { name: "Places you saved" })).toBeVisible();
  caption("Turning it on asks what to do with saved meeting places and dates.");
  await checkpoint("places");
  await page.waitForTimeout(1600);
  await page.getByRole("dialog", { name: "Places you saved" }).getByRole("button", { name: "Continue" }).click();
  await expect(page.getByRole("dialog", { name: "Choose a PIN" })).toBeVisible();
  caption("Then SocialHub's own code, asked for each time it opens.");
  await page.waitForTimeout(600);
  await checkpoint("pin");
  await page.waitForTimeout(1200);
}
