const pause = (page, ms) => page.waitForTimeout(ms);

export default async function steps(page, { caption, checkpoint }) {
  const ways = page.getByRole("region", { name: /^Ways to reach/ }).first();
  await ways.waitFor();
  await pause(page, 600);
  caption("Ways to reach: tinted tiles like Met, no heading, no Edit link");
  await checkpoint?.("tiles");
  await pause(page, 1200);
  const tile = ways.locator(".messenger-tile").first();
  const box = await tile.boundingBox();
  await page.mouse.move(box.x + box.width / 2, box.y + box.height / 2);
  await page.mouse.down();
  await pause(page, 650);
  await page.mouse.up();
  caption("Long press: icons jiggle, X removes, + adds, arrows or drag reorder");
  await pause(page, 900);
  await checkpoint?.("edit");
  await ways.getByRole("button", { name: /Drag to reorder/ }).first().focus();
  await page.keyboard.press("ArrowRight");
  caption("The leftmost one is what Message opens first");
  await pause(page, 1200);
  await checkpoint?.("reordered");
  await ways.getByRole("button", { name: "Done" }).click();
  await pause(page, 600);
  await page.getByRole("button", { name: /Delete/ }).last().scrollIntoViewIfNeeded().catch(() => {});
  caption("Pencil and trash icon buttons, encrypted footer, clear of the tab bar");
  await pause(page, 1200);
  await checkpoint?.("footer");
}
