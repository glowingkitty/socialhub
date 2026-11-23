// Proof steps for the chat list swipe actions (used by proof-capture.mjs): a slow partial swipe
// left (Archive, Delete, Mute uncover one by one), snap back, a partial swipe right, then a full
// swipe right past the lock-in point (Unread expands to full width and runs on release).
async function drag(page, row, from, to, ms = 900) {
  const box = await row.boundingBox();
  const y = box.y + box.height / 2;
  const frames = Math.round(ms / 16);
  await page.mouse.move(box.x + from * box.width, y);
  await page.mouse.down();
  for (let i = 1; i <= frames; i++) {
    const t = i / frames;
    const ease = t < 0.5 ? 2 * t * t : 1 - (-2 * t + 2) ** 2 / 2;
    await page.mouse.move(box.x + (from + (to - from) * ease) * box.width, y);
    await page.waitForTimeout(16);
  }
  await page.waitForTimeout(250);
  await page.mouse.up();
  await page.waitForTimeout(700);
}

export default async function steps(page, { device }) {
  const row = page.locator(".chat-swipe-row").first();
  await row.waitFor();
  if (device === "laptop") {
    // Desktop: the hover "⋯" offers the same six actions.
    await row.hover();
    await page.waitForTimeout(500);
    await row.locator(".row-more").click();
    await page.waitForTimeout(1200);
    await page.keyboard.press("Escape");
    await page.waitForTimeout(400);
  }
  await drag(page, row, 0.85, 0.3); // partial left: buttons uncover with the finger
  await page.mouse.click(5, 5);
  await page.waitForTimeout(600);
  await drag(page, row, 0.15, 0.6); // partial right
  await page.mouse.click(5, 5);
  await page.waitForTimeout(600);
  await drag(page, row, 0.1, 0.95, 1100); // full swipe right: Unread locks in and runs
  await page.waitForTimeout(900);
}
