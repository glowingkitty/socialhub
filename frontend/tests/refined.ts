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

/**
 * For tests that measure how the EARLIER design looks (sizes, positions, colours, its own icons).
 * They keep that look, which stays reachable with ?design=current, when the suite runs in the
 * refined one. Never for a test of what the app does: that has to pass in the design users get.
 * Call it once in the file or describe block, with the reason and the refined test beside it.
 */
export function earlierLook(test: { beforeEach: (fn: (args: { page: Page }) => Promise<void>) => void }, reason: string) {
  if (!reason) throw new Error("earlierLook needs a reason");
  test.beforeEach(async ({ page }) => { await page.addInitScript(() => localStorage.setItem("socialhub-design", "current")); });
}
