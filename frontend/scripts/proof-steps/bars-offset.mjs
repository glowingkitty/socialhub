// Proof steps for floating buttons following the bars (used by proof-capture.mjs): scrolling
// hides the bars and the floating buttons slide to the bottom edge, the back button leaves with
// the top bars, and everything comes back once scrolling stops.
const pause = (page, ms) => page.waitForTimeout(ms);

async function scroll(page) {
  await page.mouse.move(200, 450);
  for (let i = 0; i < 6; i++) { await page.mouse.wheel(0, 140); await pause(page, 60); }
}

export default async function steps(page, { caption, checkpoint }) {
  await page.locator("[data-person-id]").first().waitFor();
  await pause(page, 600);
  caption("Floating buttons sit above the tab bar while it shows");
  await pause(page, 1200);
  await checkpoint?.("list-shown");
  await scroll(page);
  caption("Scrolling hides the bars: the buttons slide down to the edge with them");
  await pause(page, 1200);
  await checkpoint?.("list-hidden");
  await pause(page, 2600);
  await page.getByRole("button", { name: /^View .*profile/ }).filter({ visible: true }).first().click();
  caption("A profile: the same, and the back button leaves with the top bars");
  await pause(page, 1400);
  await checkpoint?.("profile-shown");
  await scroll(page);
  await pause(page, 1000);
  await checkpoint?.("profile-hidden");
  caption("Once scrolling stops, everything comes back together");
  await pause(page, 3400);
  await checkpoint?.("profile-back");
}
