export default async function steps(page, { device, caption, checkpoint }) {
  await page.goto(new URL("/?panel=profile:lena#people", page.url()).href);
  const profile = page.getByRole("region", { name: "Profile details" });
  const bar = profile.getByRole("tablist", { name: "Profile sections" });
  const tabs = bar.getByRole("tab");
  await bar.evaluate((node) => node.scrollIntoView({ block: "center" }));
  async function check(tab) {
    await tab.and(bar.getByRole("tab", { selected: true })).waitFor();
    await page.waitForFunction(() => {
      const box = document.querySelector("#context-pane")?.getBoundingClientRect();
      const tab = document.querySelector('.profile-page [aria-selected="true"]')?.getBoundingClientRect();
      if (!box || !tab) return false;
      const center = window.innerWidth < 900 ? window.innerWidth / 2 : box.left + box.width / 2;
      return Math.abs(center - tab.left - tab.width / 2) <= 4;
    });
    if (await profile.locator(".grid-fab, .map-fab, .filter-fab").count()) {
      throw new Error("Floating view buttons appeared on the profile");
    }
  }
  caption("The profile opens on Posts, with the tab centred above the photo grid.");
  await check(tabs.first());
  await checkpoint("posts");
  await page.waitForTimeout(650);

  if (device === "phone") {
    caption("A horizontal swipe selects the next profile section and centres its tab.");
    const pager = await profile.locator(".profile-sections-pager").boundingBox();
    const x = Math.round(pager.x + pager.width * 0.78);
    const y = Math.round(pager.y + 105);
    const client = await page.context().newCDPSession(page);
    await client.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: [{ x, y }] });
    for (let distance = 12; distance <= 156; distance += 12) {
      await client.send("Input.dispatchTouchEvent", {
        type: "touchMove", touchPoints: [{ x: x - distance, y }],
      });
    }
    await client.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
  } else {
    caption("Selecting a neighbouring tab brings it to the centre of the profile pane.");
    await tabs.nth(1).click();
  }
  await check(tabs.nth(1));
  await page.waitForTimeout(500);
  const middle = Math.floor(await tabs.count() / 2);
  for (let index = 2; index <= middle; index++) {
    await tabs.nth(index).click();
    await check(tabs.nth(index));
  }
  await checkpoint("middle");
}
