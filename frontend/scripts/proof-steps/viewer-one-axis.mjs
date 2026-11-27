// Proof steps for Marco's second 27 Nov list (used by proof-capture.mjs): a contact without a
// known city under "People you've met · Around the world"; the fullscreen viewer moving up and
// down only (a sideways drag does nothing), hidden controls staying hidden across items until
// a tap, and the subtle translucent up and down chevrons.
const pause = (page, ms) => page.waitForTimeout(ms);

async function drag(page, from, to, steps = 18) {
  await page.mouse.move(from.x, from.y);
  await page.mouse.down();
  for (let i = 1; i <= steps; i++) {
    await page.mouse.move(from.x + ((to.x - from.x) * i) / steps, from.y + ((to.y - from.y) * i) / steps);
    await pause(page, 16);
  }
  await page.mouse.up();
}

export default async function steps(page, { width, height, caption, checkpoint }) {
  // A saved contact without any city (browser-local demo data). Following and unfollowing
  // someone makes the app store its full demo state first; then the contact is added to it.
  await page.goto(new URL("/people?person=amina", page.url()).href);
  const follow = page.locator(".context-pane .profile-header").getByRole("button", { name: /^Follow(ing)?$/ });
  await follow.click();
  await follow.click();
  await page.evaluate(() => {
    const key = "socialhub-ui-demo-v1";
    const saved = JSON.parse(localStorage.getItem(key));
    saved.contacts = [{ id: "proof-somewhere", name: "Robin", email: "", phone: "", notes: "", accounts: [], addedAt: "2026-11-27T10:00:00Z", homeCities: [] }, ...(saved.contacts ?? [])];
    localStorage.setItem(key, JSON.stringify(saved));
  });
  await page.goto(new URL("/#people", page.url()).href);
  await page.reload();
  const section = page.locator('[data-group="circle-d:unplaced"]');
  await section.waitFor();
  await section.scrollIntoViewIfNeeded();
  caption("No known city: People you've met · Around the world");
  await pause(page, 1600);
  await checkpoint?.("around-the-world");

  await page.goto(new URL("/#posts", page.url()).href);
  await page.getByRole("button", { name: "Open photo fullscreen" }).first().click();
  const stage = page.getByRole("group", { name: "Fullscreen media surface" });
  await stage.waitFor();
  await pause(page, 900);
  caption("Subtle up and down chevrons on a translucent disc");
  await checkpoint?.("viewer-chevrons");
  const mid = { x: width / 2, y: height * 0.5 };
  caption("A sideways swipe does nothing");
  await drag(page, mid, { x: width * 0.12, y: mid.y });
  await pause(page, 900);
  caption("Swipe up for the next item, down for the previous one");
  await drag(page, { x: mid.x, y: height * 0.72 }, { x: mid.x, y: height * 0.32 });
  await pause(page, 1100);
  caption("Tap hides the controls…");
  await page.mouse.click(mid.x, height * 0.42);
  await pause(page, 1200);
  await drag(page, { x: mid.x, y: height * 0.72 }, { x: mid.x, y: height * 0.32 });
  await pause(page, 900);
  caption("…and they stay hidden while swiping on");
  await checkpoint?.("hidden-persists");
  await drag(page, { x: mid.x, y: height * 0.72 }, { x: mid.x, y: height * 0.32 });
  await pause(page, 1100);
  caption("Tap again to show them");
  await page.mouse.click(mid.x, height * 0.42);
  await pause(page, 1400);
  await checkpoint?.("controls-back");
}
