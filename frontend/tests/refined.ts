import { expect, test as base, type Locator, type Page } from "@playwright/test";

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

/** Whether the open page shows the refined design: for the few steps that take another way there. */
export const inNewLook = (page: Page) => page.evaluate(() => document.documentElement.dataset.design === "refined");

/** What lies behind a sheet or dialog steps back: the refined design dims it, the earlier one blurs it. */
export async function expectBackdrop(surface: Locator) {
  const backdrop = () => surface.evaluate((node) => {
    const style = getComputedStyle(node, "::backdrop");
    return { blur: style.backdropFilter, dim: style.backgroundColor };
  });
  if (await inNewLook(surface.page())) await expect.poll(backdrop).toEqual({ blur: "none", dim: "rgba(8, 5, 3, 0.5)" });
  else await expect.poll(async () => (await backdrop()).blur).toContain("blur(");
}

/** A group's invite link: in "Invite people" itself, in the refined design behind its QR button. */
export async function openInviteLink(page: Page) {
  if (await inNewLook(page)) await page.getByRole("dialog", { name: "Invite people" }).getByRole("button", { name: "Invite via link" }).click();
}
