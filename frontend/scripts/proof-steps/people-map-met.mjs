// Proof: the People map's where-we-met pins (handshake), the tap card with place and date, the
// legend toggles, and the own home address visibility choice (docs/specs/people-map.md).
const pause = (page, ms) => page.waitForTimeout(ms);

export default async function steps(page, { caption, checkpoint }) {
  caption("People map: a house where people live, a handshake where you met");
  await page.getByRole("button", { name: "Show map" }).click();
  const map = page.getByRole("region", { name: "Map of people" });
  await map.locator(".leaflet-tile-loaded").first().waitFor();
  await pause(page, 1600);
  await checkpoint?.("map");
  caption("Tap a handshake: where and when you met, then View profile");
  await map.getByRole("button", { name: "Lena, where you met" }).click();
  await pause(page, 1600);
  await checkpoint?.("met-card");
  await map.getByRole("button", { name: "View profile" }).click();
  await pause(page, 1500);
  await checkpoint?.("profile");
  await page.locator(".context-pane").getByRole("button", { name: /^Back to|People/ }).first().click();
  await pause(page, 900);
  caption("The legend hides or shows each kind of pin");
  const legend = map.getByRole("group", { name: "Map pins" });
  await legend.getByRole("button", { name: "Where we met" }).click();
  await pause(page, 1300);
  await checkpoint?.("homes-only");
  await legend.getByRole("button", { name: "Where we met" }).click();
  await legend.getByRole("button", { name: "Home" }).click();
  await pause(page, 1300);
  await checkpoint?.("met-only");
  await legend.getByRole("button", { name: "Home" }).click();
  caption("Your home address: close friends only by default, or everyone you've met");
  await page.locator("header.app-header").getByRole("button", { name: "Your profile", exact: true }).click();
  await page.locator(".context-pane").getByRole("tab", { name: "About me", exact: true }).click();
  const section = page.locator(".context-pane").getByRole("region", { name: "Home address" });
  await section.scrollIntoViewIfNeeded();
  await pause(page, 1200);
  await checkpoint?.("own-address");
  await section.getByRole("radio", { name: "Everyone I’ve met" }).check();
  await pause(page, 1300);
  await checkpoint?.("own-address-met");
}
