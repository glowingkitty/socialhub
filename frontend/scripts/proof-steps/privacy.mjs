// Proof steps for GDPR (used by proof-capture.mjs): the settings menu with the four legal links
// and "Your data", the Imprint, "Export my data" with its progress, then "Delete account" with the
// explanation and the DELETE confirmation, ending on the "Your data was deleted" screen.
async function openMenu(page, group) {
  const menu = page.getByRole("dialog", { name: "Settings" });
  if (!(await menu.isVisible())) {
    await page.locator('button[aria-label="Open menu"]:visible,button[aria-label="Open settings"]:visible').first().click();
    await menu.waitFor();
    await page.waitForTimeout(900);
  }
  const back = menu.getByRole("button", { name: "Back to Settings" });
  if (await back.isVisible()) await back.click();
  if (group) {
    await menu.getByRole("button", { name: group, exact: true }).click();
    await page.waitForTimeout(700);
  }
}

export default async function steps(page) {
  await page.locator("[data-person-id]").first().waitFor();
  await page.waitForTimeout(600);
  await openMenu(page, "Legal");
  await page.getByRole("navigation", { name: "Legal" }).getByRole("link", { name: "Imprint", exact: true }).click();
  const imprint = page.getByRole("dialog", { name: "Imprint" });
  await imprint.waitFor();
  await page.waitForTimeout(1600);
  await imprint.getByRole("button", { name: "Close Imprint" }).click();
  await page.waitForTimeout(500);
  await openMenu(page, "Data: export and import");
  await page.getByRole("button", { name: "Export my data" }).click();
  const exporting = page.getByRole("dialog", { name: "Export my data" });
  await exporting.waitFor();
  await page.waitForTimeout(1000);
  const download = page.waitForEvent("download");
  await exporting.getByRole("button", { name: "Export", exact: true }).click();
  await download;
  await exporting.getByRole("status").getByText(/Saved socialhub-export-/).waitFor();
  await page.waitForTimeout(1300);
  await exporting.getByRole("button", { name: "Done" }).click();
  await page.waitForTimeout(400);
  await openMenu(page);
  await page.getByRole("button", { name: "Delete account" }).click();
  const dialog = page.getByRole("dialog", { name: "Delete account" });
  await dialog.waitFor();
  await page.waitForTimeout(2200);
  await dialog.getByLabel("Type DELETE to confirm").pressSequentially("DELETE", { delay: 120 });
  await page.waitForTimeout(500);
  await dialog.getByRole("button", { name: "Delete", exact: true }).click();
  await page.getByRole("dialog", { name: "Account deleted" }).waitFor();
  await page.waitForTimeout(1500);
}
