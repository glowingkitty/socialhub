import { expect } from "@playwright/test";

export default async function languagePreview(page, { caption, checkpoint }) {
  const language = page.getByRole("group", { name: "Language", exact: true });
  await expect(language).toBeVisible();
  await expect(language.getByRole("button")).toHaveCount(3);
  caption("The language picker follows the browser by default.");
  await language.getByRole("button", { name: "Deutsch" }).click();
  const german = page.getByRole("group", { name: "Sprache", exact: true });
  await expect(german.getByRole("button", { name: "Deutsch" })).toHaveAttribute("aria-pressed", "true");
  await expect(page.locator("html")).toHaveAttribute("lang", "de");
  caption("The picker switches to German immediately.");
  await page.locator("[data-language-setting]").evaluate(async element => {
    await Promise.allSettled(element.getAnimations({ subtree: true }).map(animation => animation.finished));
  });
  await checkpoint("german");
}
