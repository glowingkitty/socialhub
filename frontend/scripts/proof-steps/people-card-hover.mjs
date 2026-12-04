// People cards: the large profile picture (or initials) at rest; on a pointer device hovering a
// card shrinks the picture into the corner and reveals the background, moving away restores it.
// Phones (no hover) keep the large picture.
const pause = (page, ms) => page.waitForTimeout(ms);

export default async function steps(page, { caption, checkpoint, device }) {
  const cards = page.locator(".people-grid .profile-card");
  await cards.first().waitFor();
  await pause(page, 1500);
  caption("People cards show the large profile picture by default");
  await checkpoint?.("rest");
  if (device === "phone") {
    caption("Touch screens keep the large picture; scrolling shows more cards");
    await page.mouse.wheel(0, 900);
    await pause(page, 1200);
    await checkpoint?.("phone-scrolled");
    return;
  }
  for (const index of [0, 2]) {
    const card = cards.nth(index);
    caption("Hover: the picture shrinks into the corner and the background shows");
    await card.hover();
    await pause(page, 1400);
    await checkpoint?.(`hover-${index}`);
    caption("Move away: the picture grows back to full size");
    await page.mouse.move(5, 5);
    await pause(page, 1200);
  }
  // A dummy profile behaves the same.
  for (let i = 0; i < 30 && !(await page.locator(".people-grid .profile-card .dummy-label").count()); i++) {
    await page.mouse.wheel(0, 1600);
    await pause(page, 300);
  }
  const dummy = page.locator(".people-grid .profile-card").filter({ has: page.locator(".dummy-label") }).first();
  await dummy.scrollIntoViewIfNeeded();
  await pause(page, 800);
  caption("Dummy profiles work the same way");
  await dummy.hover();
  await pause(page, 1400);
  await checkpoint?.("hover-dummy");
  await page.mouse.move(5, 5);
  await pause(page, 1000);
}
