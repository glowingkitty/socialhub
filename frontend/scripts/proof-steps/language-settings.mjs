import { expect } from "@playwright/test";

export default async function languageSettings(page, { caption, checkpoint }) {
  const opener = page.locator('button[aria-label="Open menu"]:visible, button[aria-label="Open settings"]:visible');
  await opener.first().click();
  const menu = page.getByRole("dialog", { name: "Settings" });
  await menu.getByRole("button", { name: "Appearance", exact: true }).click();
  const row = menu.getByTestId("language-setting");
  await expect(row).toContainText("Automatic");
  await row.click();
  const sheet = page.getByRole("dialog", { name: "Language" });
  await expect(sheet.getByRole("radio", { name: /^System default/ })).toBeChecked();
  caption("Appearance settings offer English, German and the system language.");
  await checkpoint("system");

  await sheet.getByRole("radio", { name: "Deutsch" }).check();
  await expect(sheet).toHaveCount(0);
  await expect(page.locator("html")).toHaveAttribute("lang", "de");
  await expect(menu.getByTestId("language-setting")).toContainText("Deutsch");
  caption("The settings switch to German in place.");
  await page.waitForTimeout(400); // the sheet finishes closing before the shot
  await checkpoint("german");

  await page.reload();
  await expect(page.locator("html")).toHaveAttribute("lang", "de");
  await expect(page.getByRole("link", { name: "Leute", exact: true }).first()).toBeVisible();
  caption("The German selection persists when the app reloads.");
}
