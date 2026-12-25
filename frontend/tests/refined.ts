import { test as base, type Page } from "@playwright/test";

/** A component preview in the refined design (docs/ui/refined), dark unless asked otherwise. */
export async function openRefined(page: Page, component: string, variant = "", theme: "dark" | "light" = "dark") {
  await page.goto(`/dev/preview/${component}?chrome=0&design=refined&theme=${theme}${variant ? `&variant=${variant}` : ""}`);
  await page.locator("[data-preview-ready]").waitFor({ state: "attached" });
}

/** The app itself in the refined design, as if its link had been opened before. */
export const test = base.extend({
  context: async ({ context }, use) => {
    await context.addInitScript(() => localStorage.setItem("socialhub-design", "refined"));
    await use(context);
  },
});
export { expect } from "@playwright/test";
