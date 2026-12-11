import { expect } from "@playwright/test";

export default async function record(page, { caption, checkpoint }) {
  await page.goto(new URL("/dev/preview/ContactDiscoveryConsent?chrome=0", page.url()).href);
  const consent = page.getByRole("checkbox", { name: "Let people who have my handle/number find me" });
  await expect(consent).not.toBeChecked();
  caption("Contact discovery starts off.");
  await checkpoint("consent-off");
  await page.waitForTimeout(1600);
  await consent.check();
  await expect(consent).toBeChecked();
  caption("Turn on discoverability.");
  await checkpoint("consent-on");
  await page.waitForTimeout(1600);
  await consent.uncheck();
  await expect(consent).not.toBeChecked();
  await page.goto(new URL("/dev/preview/ContactDiscoveryMatch?chrome=0&variant=failed", page.url()).href);
  await expect(page.getByText("Anna is now on SocialHub")).toBeVisible();
  caption("A synthetic match uses the contact’s saved name and offers Connect.");
  await checkpoint("match");
  await page.waitForTimeout(2200);
  await page.getByRole("button", { name: "Connect", exact: true }).click();
  await expect(page.getByRole("alert")).toBeVisible();
  caption("The preview simulates a failed connection. Connect is available for retry.");
  await page.waitForTimeout(2600);
}
