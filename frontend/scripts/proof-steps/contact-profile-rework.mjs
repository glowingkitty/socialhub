const pause = (page, ms) => page.waitForTimeout(ms);

export default async function steps(page, { caption, checkpoint }) {
  const ways = page.getByRole("region", { name: /^Ways to reach/ }).first();
  await ways.waitFor();
  await pause(page, 800);
  caption("One scrolling row: added ways, then greyed ones to add. Invite left of Message");
  await checkpoint?.("profile");
  await pause(page, 1200);
  await ways.getByRole("button", { name: /^Add Telegram/ }).scrollIntoViewIfNeeded();
  await ways.getByRole("button", { name: /^Add Telegram/ }).click();
  caption("Tap a greyed one: an inline field opens below the row");
  await pause(page, 900);
  await checkpoint?.("inline");
  await ways.getByRole("button", { name: "Cancel" }).click();
  const tile = ways.locator(".messenger-tile:not(.suggest-tile)").first();
  const box = await tile.boundingBox();
  await page.mouse.move(box.x + box.width / 2, box.y + box.height / 2);
  await page.mouse.down();
  await pause(page, 650);
  await page.mouse.up();
  caption("Long press: tiles jiggle, × removes, drag to reorder, Done");
  await pause(page, 900);
  await checkpoint?.("edit");
  await ways.getByRole("button", { name: "Done" }).click();
  await pause(page, 400);
  const tab = page.getByRole("tab", { name: "Posts", exact: true });
  await tab.click();
  caption("Empty tab: its icon and a clear Invite button");
  await pause(page, 1000);
  await checkpoint?.("empty-tab");
}
