// Proof steps for Settings (used by proof-capture.mjs): ••• opens the groups with icons, a group
// page with one "‹ Settings" back button, and the scrollable list on small screens.
const pause = (page, ms) => page.waitForTimeout(ms);

export default async function steps(page, { caption, checkpoint }) {
  await page.locator("[data-person-id]").first().waitFor();
  await pause(page, 600);
  await page.locator('button[aria-label="Open menu"]:visible,button[aria-label="Open settings"]:visible').first().click();
  const menu = page.getByRole("dialog", { name: "Settings" });
  await menu.waitFor();
  caption("Settings: clear groups with icons, Delete account last");
  await pause(page, 1600);
  await checkpoint?.("groups");
  await menu.getByRole("button", { name: "Appearance", exact: true }).click();
  caption("Each group opens on its own page with one back button");
  await pause(page, 1500);
  await checkpoint?.("appearance");
  await menu.getByRole("button", { name: "Back to Settings" }).click();
  await pause(page, 500);
  await menu.getByRole("button", { name: "Data: export and import", exact: true }).click();
  caption("Export, add and import contacts live under Data");
  await pause(page, 1500);
  await checkpoint?.("data");
  await menu.getByRole("button", { name: "Back to Settings" }).click();
  await pause(page, 500);
  await menu.getByRole("button", { name: "Legal", exact: true }).click();
  caption("Legal documents in their own group");
  await pause(page, 1400);
  await checkpoint?.("legal");
  await menu.getByRole("button", { name: "Close settings" }).click();
  await pause(page, 500);
}
