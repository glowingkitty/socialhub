import type { Page } from "@playwright/test";
import * as fixtures from "../../src/lib/fixtures";
import { expect, test } from "../refined";

// Search, map and filter of the main lists belong to the main lists (Marco, 25 Dec 2026). An opened page has at
// most one filter button, in the page above the section it filters, so it covers nothing and never moves by itself.
const OPENED: [string, string][] = [
  ["person", "/?panel=profile:lena&person=lena#people"], ["own-profile", "/?panel=profile:me#posts"],
  ["event", "/?panel=event:crafting#events"], ["space", "/?panel=space:xhain#communities"], ["post", "/?panel=post:my-workbench-update#posts"],
];
const SIZES: [string, number, number][] = [["phone-664", 390, 664], ["phone-844", 390, 844], ["ipad", 820, 1180], ["laptop", 1440, 900]];

const buttons = (page: Page) => page.locator("#context-pane").getByRole("button", { name: /^(Search and filter|Search this section|Show map|Show grid|Show list|Show controls)$/ });
const shot = (page: Page, name: string) => process.env.SHOTS ? page.screenshot({ path: `${process.env.SHOTS}/${test.info().project.name}-${name}.png` }) : undefined;

for (const [size, width, height] of SIZES) for (const [name, url] of OPENED)
  test(`${size}: an opened ${name} has none of the list's buttons, moving or not`, async ({ page }) => {
    await page.setViewportSize({ width, height });
    await page.goto(url);
    const pane = page.locator("#context-pane");
    await expect(pane.locator("h1, .post-card, .author").first()).toBeVisible();
    await page.waitForTimeout(500);
    const none = async (when: string) => {
      const seen = await buttons(page).evaluateAll((nodes) => nodes.filter((node) => node.checkVisibility({ visibilityProperty: true, opacityProperty: true })).map((node) => ({
        name: node.getAttribute("aria-label"), fixed: !!node.closest(".view-pill") || getComputedStyle(node).position === "fixed" })));
      expect(seen.filter((button) => button.fixed || button.name !== "Search and filter"), when).toEqual([]);
      expect(seen.length, when).toBeLessThanOrEqual(1);
      if (width < 900) expect(await page.locator(".view-pill").evaluateAll((pills) => pills.filter((pill) => { const box = pill.getBoundingClientRect();
        return pill.contains(document.elementFromPoint(box.x + box.width / 2, box.y + box.height / 2)); }).length), `${when}: the list's own pill`).toBe(0);
    };
    await none("at rest");
    await shot(page, `${size}-${name}`);
    await pane.evaluate((node) => {
      const touch = (type: string, down: boolean) => node.dispatchEvent(Object.defineProperty(new Event(type, { bubbles: true }), "touches", { value: down ? [{ clientX: 9, clientY: 9 }] : [] }));
      touch("touchstart", true); touch("touchmove", true); node.scrollBy(0, 200);
    });
    await page.waitForTimeout(400);
    await none("moving");
    await shot(page, `${size}-${name}-moving`);
    await pane.evaluate((node) => node.dispatchEvent(Object.defineProperty(new Event("touchend", { bubbles: true }), "touches", { value: [] })));
    await page.waitForTimeout(500);
    await none("after moving");
  });

test("a person's posts: one button filters them, their other views are in it, and a map has its way back", async ({ page }) => {
  await page.goto("/?panel=profile:lena&person=lena#posts");
  const pane = page.locator("#context-pane");
  const group = pane.getByRole("group", { name: "Profile post views" });
  await expect(group.getByRole("button")).toHaveCount(1);
  const call = (await pane.locator(".action-row").first().boundingBox())!, filter = (await group.getByRole("button").boundingBox())!;
  expect(filter.y, "it stands below the person's own buttons").toBeGreaterThan(call.y + call.height);
  const choose = async (name: string) => {
    await group.getByRole("button", { name: "Search and filter" }).click();
    await page.getByRole("dialog", { name: "Filter posts" }).getByRole("button", { name, exact: true }).click();
    await expect(page.getByRole("dialog", { name: "Filter posts" })).toBeHidden();
  };
  await choose("Show list");
  await expect(pane.locator(".post-entry").first()).toBeVisible();
  await choose("Show map");
  await expect(pane.locator(".section-map-wrap.expanded")).toBeVisible();
  await shot(page, "person-map");
  await group.getByRole("button", { name: "Hide map" }).click();
  await expect(pane.locator(".section-map-wrap.expanded")).toHaveCount(0);
  await group.getByRole("button", { name: "Search and filter" }).click();
  await shot(page, "person-filter-sheet");
  await page.getByRole("dialog", { name: "Filter posts" }).getByRole("searchbox").fill("printing table");
  await page.keyboard.press("Escape");
});

// What the button group could do with a keyboard or a screen reader still works: opening the map.
for (const many of [true, false])
  test(`the map of a person's ${many ? "many" : "few"} events opens and closes with the keyboard`, async ({ page }) => {
    // Nobody in the demo goes to five events: here Lena does.
    const seed = structuredClone({ ...fixtures, schemaVersion: 5 });
    if (many) for (const event of seed.events.slice(0, 7)) if (!event.attendees.includes("lena")) event.attendees.push("lena");
    await page.addInitScript((data) => localStorage.setItem("socialhub-ui-demo-v1", JSON.stringify(data)), seed);
    await page.goto("/?panel=profile:lena&person=lena#people");
    const pane = page.locator("#context-pane");
    await pane.getByRole("tab", { name: "Events" }).click();
    const group = pane.getByRole("group", { name: "Profile event views" });
    const expanded = pane.locator(".section-map-wrap.expanded");
    if (many) {
      await group.getByRole("button", { name: "Search and filter" }).press("Enter");
      const sheet = page.getByRole("dialog", { name: "Filter events" });
      await expect(sheet).toBeVisible();
      await shot(page, "person-events-sheet");
      await sheet.getByRole("button", { name: "Show map", exact: true }).press("Enter");
      await expect(sheet).toBeHidden();
    } else {
      const show = group.getByRole("button", { name: "Show map" });
      await expect(group.getByRole("button")).toHaveCount(1);
      expect((await group.boundingBox())!.height, "nothing to see for a finger").toBeLessThan(2);
      await page.keyboard.press("Tab");
      await show.focus();
      expect((await group.boundingBox())!.height, "seen with the keyboard").toBeGreaterThan(40);
      await shot(page, "person-few-events-key");
      await page.keyboard.press("Enter");
    }
    await expect(expanded).toBeVisible();
    const hide = group.getByRole("button", { name: "Hide map" });
    if (!many) await expect(hide).toBeFocused();
    await hide.press("Enter");
    await expect(expanded).toHaveCount(0);
  });

test("too few posts: no button to see, and no post is missing", async ({ page }) => {
  await page.goto("/?panel=profile:sofia&person=sofia#posts");
  const pane = page.locator("#context-pane");
  await expect(pane.locator(".post-entry, .post-grid-tile").first()).toBeVisible();
  const group = pane.getByRole("group", { name: "Profile post views" });
  await expect(group.getByRole("button", { name: "Search and filter" })).toHaveCount(0);
  expect((await group.boundingBox())!.height).toBeLessThan(2);
});

// Without the button there is no other view to choose, so the one shown has to lead to every post and all its text.
const LONG = `${Array.from({ length: 420 }, (_, index) => `w${index}`).join(" ")} #lastword`;
for (const [pictures, by] of [[true, "tap"], [true, "keyboard"], [false, "scrolling"]] as const)
  test(`few posts${pictures ? ", all with pictures" : ", one without a picture"}: each opens with its whole text by ${by}`, async ({ page }) => {
    const seed = structuredClone({ ...fixtures, schemaVersion: 5 });
    for (const post of seed.posts) if (post.authorId === "sofia") post.authorId = "marco";
    const model = fixtures.posts.find(({ id }) => id === "supper-leftovers")!, { image } = fixtures.posts.find((post) => post.image && !post.video)!;
    for (const id of ["one", "two", "three"])
      seed.posts.push({ ...model, id: `few-${id}`, text: `${id} ${LONG}`, audience: "public", comments: [], image: pictures || id !== "two" ? image : undefined });
    await page.addInitScript((data) => localStorage.setItem("socialhub-ui-demo-v1", JSON.stringify(data)), seed);
    await page.goto("/?panel=profile:sofia&person=sofia#posts");
    const pane = page.locator("#context-pane");
    await expect(pane.locator('[data-post-id^="few-"]').first()).toBeVisible();
    await expect(pane.locator(".post-grid-tile")).toHaveCount(pictures ? 3 : 0);
    await expect(pane.getByRole("group", { name: "Profile post views" }).getByRole("button", { name: "Search and filter" })).toHaveCount(0);
    for (const id of ["one", "two", "three"]) {
      const post = pane.locator(`[data-post-id="few-${id}"]`).first();
      let text = post.locator(".post-text");
      if (!pictures) await post.scrollIntoViewIfNeeded();
      if (pictures) {
        await expect(post, "a screen reader hears which post it is").toHaveAccessibleName(new RegExp(id));
        if (by === "tap") await post.click();
        else await post.press("Enter");
        text = page.locator(".media-viewer .viewer-text");
      }
      await expect(text).toContainText(id);
      await expect(text).toContainText("#lastword");
      // The last word can be brought into view: by the keyboard in the viewer, or by scrolling.
      if (pictures && by === "keyboard") { await text.focus(); await page.keyboard.press("End"); }
      else await text.evaluate((node) => { const end = document.createRange(); end.selectNodeContents(node); end.collapse(false); const box = node.getBoundingClientRect();
        if (node.scrollHeight > node.clientHeight + 1) node.scrollTop = node.scrollHeight; else if (box.bottom > innerHeight) node.scrollIntoView({ block: "end", behavior: "instant" }); });
      await expect.poll(() => text.evaluate((node) => {
        const range = document.createRange(); range.selectNodeContents(node);
        const last = [...range.getClientRects()].at(-1)!, box = node.getBoundingClientRect();
        return last.bottom <= box.bottom + 2 && last.bottom <= innerHeight + 2 && last.top >= 0;
      }), "the last word can be read").toBe(true);
      await shot(page, `few-${pictures}-${by}-${id}`);
      if (pictures) { await page.keyboard.press("Escape"); await expect(page.locator(".media-viewer")).toHaveCount(0); }
    }
  });

test("with large text the filter button still stands alone and in full", async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 664 });
  await page.goto("/?panel=profile:lena&person=lena#posts");
  await page.addStyleTag({ content: "html { font-size: 200% !important }" });
  const button = page.locator("#context-pane .section-filter").getByRole("button");
  await button.evaluate((node) => node.scrollIntoView({ block: "center", behavior: "instant" }));
  await page.waitForTimeout(500);
  await expect(button).toBeInViewport({ ratio: 1 });
  expect(await button.evaluate((node) => { const box = node.getBoundingClientRect(); return node.contains(document.elementFromPoint(box.x + box.width / 2, box.y + box.height / 2)); })).toBe(true);
  await shot(page, "person-large-text");
});
