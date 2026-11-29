// Proof steps for detail navigation (used by proof-capture.mjs): the tab bar stays on a profile,
// an event and a space; phones show only the back button top left; Back returns where you came from.
const pause = (page, ms) => page.waitForTimeout(ms);

export default async function steps(page, { caption, checkpoint }) {
  await page.locator("[data-person-id]").first().waitFor();
  await pause(page, 600);
  await page.getByRole("button", { name: /^View .*profile/ }).first().click();
  caption("A profile keeps the tab bar; on phones only “‹ People” sits top left");
  await pause(page, 1600);
  await checkpoint?.("profile");
  await page.getByRole("navigation", { name: "Main navigation" }).getByRole("link", { name: "Events", exact: true }).click();
  await pause(page, 900);
  await page.getByRole("button", { name: /^View / }).filter({ visible: true }).first().click();
  caption("Events too: the tab bar stays, the back button names where it goes");
  await pause(page, 1600);
  await checkpoint?.("event");
  await page.locator("#context-pane").getByRole("button", { name: /^Back to /i }).first().click();
  caption("Back returns to the screen you came from");
  await pause(page, 1200);
  await page.getByRole("navigation", { name: "Main navigation" }).getByRole("link", { name: "Spaces", exact: true }).click();
  await pause(page, 900);
  await page.getByRole("button", { name: /^View / }).filter({ visible: true }).first().click();
  await pause(page, 1400);
  await checkpoint?.("space");
}
