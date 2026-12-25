import type { Page } from "@playwright/test";

/** A component preview in the refined design (docs/ui/refined), dark unless asked otherwise. */
export async function openRefined(page: Page, component: string, variant = "", theme: "dark" | "light" = "dark") {
  await page.goto(`/dev/preview/${component}?chrome=0&design=refined&theme=${theme}${variant ? `&variant=${variant}` : ""}`);
  await page.locator("[data-preview-ready]").waitFor({ state: "attached" });
}
