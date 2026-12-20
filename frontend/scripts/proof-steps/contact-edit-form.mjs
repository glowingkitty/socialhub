const pause = (page, ms) => page.waitForTimeout(ms);

export default async function steps(page, { caption, checkpoint }) {
  await page.getByText("Ways to reach").first().waitFor();
  await pause(page, 800);
  caption("Edit contact: the profile's header, grouped sections with icons");
  await checkpoint?.("top");
  await pause(page, 1000);
  await page.mouse.move(200, 500);
  for (let i = 0; i < 5; i++) { await page.mouse.wheel(0, 260); await pause(page, 150); }
  caption("Save is pinned at the bottom; content scrolls above it");
  await pause(page, 800);
  await checkpoint?.("bottom");
  await pause(page, 800);
}
