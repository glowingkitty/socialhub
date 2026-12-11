import { expect } from "@playwright/test";

export default async function languageSettings(page, { caption, checkpoint }) {
  const opener = page.locator('button[aria-label="Open menu"]:visible, button[aria-label="Open settings"]:visible');
  await opener.first().click();
  const menu = page.getByRole("dialog", { name: "Settings" });
  await menu.getByRole("button", { name: "Appearance", exact: true }).click();
  const picker = menu.getByRole("combobox", { name: "Language", exact: true });
  await expect(picker).toHaveValue("system");
  caption("Appearance settings offer English, German and the system language.");
  await checkpoint("system");

  await picker.selectOption("de");
  await expect(page.getByRole("combobox", { name: "Sprache", exact: true })).toHaveValue("de");
  await expect(page.locator("html")).toHaveAttribute("lang", "de");
  caption("The settings switch to German in place.");
  await checkpoint("german");

  await page.reload();
  await expect(page.locator("html")).toHaveAttribute("lang", "de");
  await expect(page.getByRole("link", { name: "Leute", exact: true }).first()).toBeVisible();
  caption("The German selection persists when the app reloads.");
}
