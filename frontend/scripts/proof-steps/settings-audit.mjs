// Settings audit: every settings group page at the current device size, scrolled screen by
// screen (one checkpoint per screen). Used for before/after reviews of the settings layout:
//   node frontend/scripts/proof-capture.mjs --name settings-audit --hash people \
//        --steps frontend/scripts/proof-steps/settings-audit.mjs --devices phone [--theme dark]
// SETTINGS_AUDIT_GROUPS=privacy,notifications limits it to those groups.
const pause = (page, ms) => page.waitForTimeout(ms);

export default async function steps(page, { checkpoint }) {
  await page.locator("[data-person-id]").first().waitFor();
  await pause(page, 500);
  await page.locator('button[aria-label="Open menu"]:visible,button[aria-label="Open settings"]:visible').first().click();
  const menu = page.getByRole("dialog", { name: "Settings" });
  await menu.waitFor();
  await pause(page, 400);
  const only = (process.env.SETTINGS_AUDIT_GROUPS || "").split(",").filter(Boolean);
  const ids = await menu.locator("[data-settings-group]").evaluateAll((rows) => rows.map((row) => row.getAttribute("data-settings-group")));
  if (!only.length) await shots(page, menu, "menu", checkpoint);
  for (const id of ids) {
    if (only.length && !only.includes(id)) continue;
    if (id === "delete") continue;
    await menu.locator(`[data-settings-group="${id}"]`).click();
    await pause(page, 700);
    await shots(page, menu, id, checkpoint);
    // The sheets behind a tap: check-ins and the first "More about these settings".
    for (const [name, selector] of [["checkins", '[data-testid="checkins-row"]'], ["more", '[data-testid="settings-more"]']]) {
      const row = menu.locator(selector).first();
      if (!(await row.count())) continue;
      await row.scrollIntoViewIfNeeded();
      await row.click();
      await pause(page, 600);
      await checkpoint?.(`${id}-${name}`);
      await page.keyboard.press("Escape");
      await pause(page, 400);
    }
    await menu.getByRole("button", { name: "Back to Settings" }).click();
    await pause(page, 400);
  }
}

/** Screenshots of the whole scrolled page, one screen at a time. */
async function shots(page, menu, id, checkpoint) {
  const box = await menu.evaluate((el) => ({ height: el.scrollHeight, view: el.clientHeight }));
  const step = Math.max(200, box.view - 80);
  let n = 1;
  for (let top = 0; ; top += step) {
    await menu.evaluate((el, y) => el.scrollTo({ top: y, behavior: "instant" }), top);
    await pause(page, 250);
    await checkpoint?.(`${id}-${String(n++).padStart(2, "0")}`);
    if (top + box.view >= box.height || n > 12) break;
  }
  await menu.evaluate((el) => el.scrollTo({ top: 0, behavior: "instant" }));
}
