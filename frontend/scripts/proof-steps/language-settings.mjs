import { expect } from "@playwright/test";

export default async function languageSettings(page, { caption, checkpoint }) {
  const opener = page.locator('button[aria-label="Open menu"]:visible, button[aria-label="Open settings"]:visible');
  await opener.first().click();
  const menu = page.getByRole("dialog", { name: "Settings" });
  await menu.getByRole("button", { name: "Appearance", exact: true }).click();
  const picker = menu.getByRole("group", { name: "Language", exact: true });
  await expect(picker.locator('[data-language-value="system"]')).toHaveAttribute("aria-pressed", "true");
  caption("Appearance settings offer English, German and the system language.");
  await checkpoint("system");

  await picker.getByRole("button", { name: "Deutsch" }).click();
  await expect(page.getByRole("group", { name: "Sprache", exact: true }).getByRole("button", { name: "Deutsch" })).toHaveAttribute("aria-pressed", "true");
  await expect(page.locator("html")).toHaveAttribute("lang", "de");
  caption("The settings switch to German in place.");
  await page.locator("[data-language-setting]").evaluate(async element => {
    await Promise.allSettled(element.getAnimations({ subtree: true }).map(animation => animation.finished));
  });
  await checkpoint("german");

  await page.reload();
  await expect(page.locator("html")).toHaveAttribute("lang", "de");
  await expect(page.getByRole("link", { name: "Leute", exact: true }).first()).toBeVisible();
  caption("The German selection persists when the app reloads.");
}
