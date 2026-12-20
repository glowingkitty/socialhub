const pause = (page, ms) => page.waitForTimeout(ms);

const KEY = "socialhub-ui-demo-v1";

export default async function steps(page, { caption, checkpoint }) {
  // An imported contact (not on SocialHub) saved in the demo data, then opened as a profile.
  await page.waitForLoadState("load");
  await page.evaluate((key) => {
    const state = JSON.parse(localStorage.getItem(key) || "{}");
    state.contacts = [{ id: "contact-robin", name: "Robin Lee", email: "", phone: "+49 151 2345678", notes: "Likes plotters and bad puns.", importSource: "addressBook",
      birthday: { m: 6, d: 14 }, addedAt: "2026-11-21T18:42:00.000Z", homeCities: ["Berlin, Germany"], meetingPlace: null,
      accounts: [{ id: "a1", platform: "signal", kind: "username", raw: "robin.42", label: "robin.42", href: null, via: "typed", addedAt: "2026-11-21T18:42:00.000Z" },
        { id: "a2", platform: "telegram", kind: "username", raw: "@robin_example", label: "@robin_example", handle: "robin_example", href: "https://t.me/robin_example", via: "typed", addedAt: "2026-11-21T18:42:00.000Z" }] }];
    localStorage.setItem(key, JSON.stringify(state));
  }, KEY);
  await page.goto(new URL("/?panel=contact:contact-robin#people", page.url()).href);
  const ways = page.getByRole("region", { name: /^Ways to reach/ }).first();
  await ways.waitFor();
  await pause(page, 800);
  caption("One scrolling row: added ways, then greyed ones to add. Invite left of Message");
  await checkpoint?.("profile");
  await pause(page, 1200);
  await ways.getByRole("button", { name: /^Add WhatsApp/ }).scrollIntoViewIfNeeded();
  await ways.getByRole("button", { name: /^Add WhatsApp/ }).click();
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
