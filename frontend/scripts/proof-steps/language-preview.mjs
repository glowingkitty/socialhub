import { expect } from "@playwright/test";

export default async function languagePreview(page, { caption, checkpoint }) {
  const language = page.getByRole("combobox", { name: "Language", exact: true });
  await expect(language).toBeVisible();
  await expect(language.locator("option")).toHaveCount(3);
  caption("The language picker follows the browser by default.");
  await language.selectOption("de");
  const german = page.getByRole("combobox", { name: "Sprache", exact: true });
  await expect(german).toHaveValue("de");
  await expect(page.locator("html")).toHaveAttribute("lang", "de");
  caption("The picker switches to German immediately.");
  await checkpoint("german");
}
