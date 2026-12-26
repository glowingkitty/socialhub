import { expect, test, type Page } from "@playwright/test";
import { openRefined } from "../refined";
import { settled } from "../settle";

// Sizes come from the boards (docs/ui/refined: Posts, Post, Comments); change them there first.
const width = (page: Page) => page.viewportSize()!.width;

test("posts list: the box, your latest post and the cards share one column and even gaps", async ({ page }) => {
  await page.goto("/posts?design=refined&theme=dark");
  await expect(page.locator(".post-card").first()).toBeVisible();
  await settled(page);
  const box = async (selector: string) => (await page.locator(`#main-content ${selector}`).first().boundingBox())!;
  const composer = await box(".posts-composer-slot");
  const row = await box(".latest-own-row");
  const card = await box(".post-card");
  const column = Math.min(720, width(page) - 32);
  for (const part of [composer, row, card]) expect(Math.round(part.width)).toBe(column);
  expect(row.height).toBe(64);
  const heading = await box(".latest-own-heading");
  expect(Math.round(heading.y - composer.y - composer.height)).toBe(width(page) >= 700 ? 28 : 24);
  expect(Math.round(row.y - heading.y - heading.height)).toBe(12);
  await expect(page.locator(".latest-own-author")).toHaveCount(0);
});

test("post card: the profile, who can see it and the place are separate buttons", async ({ page }) => {
  await openRefined(page, "PostCard");
  const card = page.locator(".post-card");
  await expect(card).toHaveCSS("border-top-width", "0px");
  await expect(card.locator(".author .avatar")).toHaveCSS("width", "48px");
  expect(await card.getByRole("button", { name: /^Post options/ }).boundingBox()).toMatchObject({ width: 44, height: 44 });
  const action = page.evaluate(() => new Promise((resolve) => document.addEventListener("preview-action", (event) => resolve((event as CustomEvent).detail), { once: true })));
  await card.locator(".author").click({ position: { x: 20, y: 20 } });
  expect(await action).toBe("author");
  await card.getByRole("button", { name: "Post details" }).click();
  await expect(page.getByRole("dialog", { name: "Post details" })).toBeVisible();
});

test("post card: like, comments and share are icons with their full names for screen readers", async ({ page }) => {
  await openRefined(page, "PostCard");
  const footer = page.locator(".post-card footer");
  await expect(footer).not.toContainText("Share");
  await expect(footer.getByRole("button", { name: "Share", exact: true })).toBeVisible();
  const like = footer.locator("[aria-pressed]");
  const count = Number(await like.locator(".like-count").innerText());
  await like.click();
  await expect(like).toHaveAttribute("aria-pressed", "true");
  await expect(like.locator(".like-count")).toHaveText(String(count + 1));
  await footer.getByRole("button", { name: /comment/i }).click();
  await expect(page.getByRole("heading", { name: "Comments" })).toBeVisible();
  await page.getByRole("button", { name: "Close comments" }).click();
  await expect(footer.locator(".counts")).toHaveAttribute("aria-expanded", "false");
});

test("open post: the whole text, round buttons, and arrows only on a laptop", async ({ page }) => {
  await openRefined(page, "PostMediaViewer", "longCaption");
  const text = page.locator(".viewer-text");
  await expect(text).toBeVisible();
  await expect(page.locator(".viewer-caption-toggle")).toHaveCount(0);
  expect(await text.evaluate((node) => node.scrollHeight > node.clientHeight)).toBe(true);
  // All of it can be read: it scrolls to its end.
  expect(await text.evaluate((node) => { node.scrollTop = node.scrollHeight; return Math.abs(node.scrollHeight - node.clientHeight - node.scrollTop) <= 1; })).toBe(true);
  expect(await page.locator(".viewer-close").boundingBox()).toMatchObject({ x: 16, y: 16, width: 52, height: 52 });
  for (const button of await page.locator(".media-actions button").all()) expect(await button.boundingBox()).toMatchObject({ width: 56, height: 56 });
  const arrow = page.locator(".viewer-next");
  if (await arrow.count()) await expect(arrow).toHaveCSS("opacity", width(page) >= 900 ? "1" : "0");
  await page.locator(".viewer-options").click();
  await page.getByRole("menuitem", { name: "Post details" }).click();
  await expect(page.getByRole("dialog", { name: "Post details" })).toBeVisible();
});

test("comments of the open post: a sheet below the picture, a panel beside it on a laptop", async ({ page }) => {
  await openRefined(page, "PostMediaViewer");
  await page.locator(".media-actions button").nth(1).click();
  const drawer = page.locator(".comment-drawer");
  await expect(drawer.getByRole("heading", { name: "Comments" })).toBeVisible();
  await settled(page);
  const panel = (await drawer.boundingBox())!;
  const media = (await page.locator(".viewer-media").boundingBox())!;
  if (width(page) >= 900) {
    expect(panel.width).toBe(404);
    expect(media.x + media.width).toBeLessThanOrEqual(panel.x);
  } else {
    expect(panel.width).toBe(width(page));
    expect(media.y + media.height).toBeLessThanOrEqual(panel.y);
  }
  // On a laptop the text and the buttons stay, beside the panel.
  if (width(page) >= 900) {
    const like = (await page.locator(".viewer-like").boundingBox())!;
    expect(like.x + like.width).toBeLessThan(panel.x);
    await expect(page.locator(".viewer-text")).toBeVisible();
  } else await expect(page.locator(".viewer-bottom")).toBeHidden();
  await drawer.getByRole("button", { name: "Close comments" }).click();
  await expect(page.locator(".viewer-bottom")).toBeVisible();
});

test("writing a comment: the microphone turns into send, emoji go in at the caret, stickers aren't offered", async ({ page }) => {
  await openRefined(page, "PostComments");
  const field = page.getByRole("textbox", { name: "Add a comment" });
  await expect(page.getByRole("button", { name: "Record audio" })).toBeVisible();
  await expect(page.getByRole("button", { name: "Post comment" })).toHaveCount(0);
  await field.fill("Well done");
  await expect(page.getByRole("button", { name: "Record audio" })).toHaveCount(0);
  await page.getByRole("button", { name: "Emoji", exact: true }).click();
  await expect(page.getByRole("tab", { name: "Stickers" })).toHaveCount(0);
  await page.locator(".emoji-cell").first().click();
  await expect(field).toHaveValue(/^Well done.+/);
  await page.getByRole("button", { name: "Post comment" }).click();
  await expect(page.locator(".comment").last()).toContainText("Well done");
  await expect(page.locator(".comment").last().locator(".comment-avatar")).toBeVisible();
  await expect(field).toHaveValue("");
});

test("plus at the top opens the box in place, further down it comes from the top and keeps the page's position", async ({ page }) => {
  await page.goto("/posts?design=refined&theme=dark");
  await expect(page.locator(".post-card").first()).toBeVisible();
  const field = page.locator("[data-post-composer] textarea");
  const plus = page.locator(".add-fab");
  const overlay = page.getByRole("dialog", { name: "Create post" });
  await plus.click();
  await expect(field).toBeFocused();
  await expect(overlay).toHaveCount(0);
  expect(await page.evaluate(() => scrollY)).toBe(0);

  await page.evaluate(() => window.scrollTo(0, 700));
  // The box folds once it has left the screen; what is being read stays where it is on the screen.
  await expect(page.locator("#main-content .post-composer[data-expanded]")).toHaveCount(0);
  await settled(page);
  const cardTop = () => page.locator("#main-content .post-card").first().evaluate((card) => Math.round(card.getBoundingClientRect().top));
  const before = await cardTop();
  await plus.evaluate((button: HTMLElement) => button.click());
  await expect(overlay.locator("[data-post-composer] textarea")).toBeFocused();
  await settled(page);
  expect(Math.round((await page.locator(".composer-overlay-panel").boundingBox())!.y)).toBe(16);
  await field.fill("Tea on Saturday?");
  // Escape in one of the box's sheets closes only that sheet.
  await overlay.getByRole("button", { name: "Add to your post" }).click();
  await expect(page.locator("dialog[open]")).toHaveCount(2);
  await page.keyboard.press("Escape");
  await expect(page.locator("dialog[open]")).toHaveCount(1);
  await expect(field).toHaveValue("Tea on Saturday?");
  await page.keyboard.press("Escape");
  await expect(overlay).toHaveCount(0);
  expect(await cardTop()).toBe(before);

  // The draft is still there, and a press beside the box closes it too.
  await plus.evaluate((button: HTMLElement) => button.click());
  await expect(field).toHaveValue("Tea on Saturday?");
  await page.mouse.click(width(page) / 2, page.viewportSize()!.height - 30);
  await expect(overlay).toHaveCount(0);
  expect(await cardTop()).toBe(before);

  // So does the box's own close button.
  await plus.evaluate((button: HTMLElement) => button.click());
  await overlay.locator(".post-composer").getByRole("button", { name: /^Close/ }).first().click();
  await expect(overlay).toHaveCount(0);
  expect(await cardTop()).toBe(before);
  await expect(page.locator("#main-content .posts-composer-slot [data-post-composer]")).toHaveCount(1);
});

test("filter: whose posts, who can see them, the order, and media, all in the shared sheet", async ({ page }) => {
  await page.goto("/posts?design=refined&theme=dark");
  await expect(page.locator(".post-card").first()).toBeVisible();
  await page.locator(".view-pill button").nth(3).click();
  const sheet = page.getByRole("dialog", { name: "Filter posts" });
  await expect(sheet).toBeVisible();
  await sheet.getByRole("radio", { name: "Close friends" }).check({ force: true });
  await sheet.getByRole("button", { name: /^Post visibility/ }).click();
  await sheet.getByRole("radio", { name: "Public posts" }).check({ force: true });
  await sheet.getByRole("button", { name: "Done" }).click();
  await expect(sheet.getByRole("button", { name: /^Post visibility/ })).toContainText("Public posts");
  const ai = sheet.getByRole("switch", { name: "Hide AI-generated media" });
  const loud = sheet.getByRole("switch", { name: "Loud mode" });
  // Off is visible too: the switch stands at the end of its row either way.
  const [box, row] = [(await ai.boundingBox())!, (await sheet.locator(".filter-switch").first().boundingBox())!];
  expect([box.width, box.height]).toEqual([52, 32]);
  expect(Math.round(row.x + row.width - box.x - box.width)).toBe(14);
  await sheet.getByText("Hide AI-generated media").click();
  await loud.click();
  await expect(ai).toBeChecked();
  await expect(loud).toBeChecked();
  await sheet.getByRole("button", { name: "Reset" }).click();
  await expect(ai).not.toBeChecked();
  await expect(sheet.getByRole("radio", { name: "Nearby" })).toBeChecked();
  await expect(sheet.getByRole("button", { name: /^Post visibility/ })).toContainText("All visible posts");
});

test("the room kept for a post that is not drawn yet is the room it takes", async ({ page }) => {
  await page.goto("/posts?design=refined&theme=dark");
  await expect(page.locator(".post-card").first()).toBeVisible();
  await settled(page);
  const kept = await page.locator("#main-content .post-entry:has(> .post-estimate)").evaluateAll((entries) =>
    entries.map((entry) => [(entry as HTMLElement).dataset.postId!, entry.querySelector(".post-estimate")!.getBoundingClientRect().height] as const));
  expect(kept.length).toBeGreaterThan(2);
  for (const [id, height] of kept) {
    const entry = page.locator(`#main-content .post-entry[data-post-id="${id}"]`);
    await entry.evaluate((node) => node.scrollIntoView({ block: "center", behavior: "instant" }));
    const card = entry.locator(".post-card");
    await expect(card).toBeVisible();
    // A line of text more or less is fine; the feed jumped by a whole header or photo before.
    await expect.poll(async () => Math.abs((await card.boundingBox())!.height - height), { message: id }).toBeLessThanOrEqual(26);
  }
});

test("post card: a tall photo stays whole where the card has to fit the window", async ({ page }) => {
  await openRefined(page, "PostCard", "portrait");
  const photo = page.locator(".post-card img.post-media");
  await expect(photo).toBeVisible();
  const wide = width(page) >= 900;
  await expect(photo).toHaveCSS("object-fit", wide ? "contain" : "cover");
  if (wide) expect((await page.locator(".post-card").boundingBox())!.height).toBeLessThanOrEqual(page.viewportSize()!.height + 1);
});

test("open post: a finger swipes to the next photo, and the hidden arrows still work by name", async ({ page }) => {
  test.skip(width(page) >= 900, "touch, on phone and iPad");
  await page.goto("/posts?design=refined&theme=dark");
  await page.getByRole("button", { name: "Open photo fullscreen" }).first().click();
  const viewer = page.getByRole("dialog", { name: "Fullscreen post media" });
  const media = viewer.locator(".viewer-media :is(img, video)").first();
  const current = () => media.evaluate((node) => node.getAttribute("alt") || node.getAttribute("src") || node.getAttribute("poster"));
  await expect(media).toBeVisible();
  await settled(page);
  const first = await current();

  const session = await page.context().newCDPSession(page);
  const { height } = page.viewportSize()!;
  const swipe = async (from: number, to: number) => {
    const at = (y: number) => [{ x: 150, y: Math.round(height * y), id: 1 }];
    await session.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: at(from) });
    for (const part of [.25, .5, .75, 1]) await session.send("Input.dispatchTouchEvent", { type: "touchMove", touchPoints: at(from + (to - from) * part) });
    await session.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
  };
  await swipe(.55, .2);
  await expect.poll(current).not.toBe(first);
  await swipe(.2, .55);
  await expect.poll(current).toBe(first);

  // A screen reader finds the arrow by its name and presses it without a touch at its place.
  const next = viewer.getByRole("button", { name: "Next media", exact: true });
  await expect(next).toHaveCSS("opacity", "0");
  await next.evaluate((button: HTMLElement) => button.click());
  await expect.poll(current).not.toBe(first);
});

test("a profile's posts use its whole column", async ({ page }) => {
  await page.goto("/?panel=profile:lena&design=refined#people");
  const feed = page.getByRole("region", { name: "Profile posts" });
  await expect(feed).toBeVisible();
  const column = await page.locator(".profile-posts-tab").evaluate((node) => node.clientWidth - 2 * Number.parseFloat(getComputedStyle(node).paddingLeft));
  await expect.poll(async () => Math.round((await feed.boundingBox())!.width)).toBe(Math.round(column));
});

test("a profile's opened map keeps the button that closes it", async ({ page }) => {
  await page.goto("/?panel=profile:lena&design=refined#people");
  const profile = page.getByRole("region", { name: "Profile details" });
  await profile.getByRole("tab", { name: "Events" }).click();
  const controls = profile.getByRole("group", { name: "Profile event views" });
  // The small map above the events opens with a tap; the section has no map button of its own.
  const map = profile.getByRole("region", { name: "Map of events" });
  await expect(map.locator(".leaflet-marker-icon").first()).toBeVisible();
  await map.click({ position: { x: 12, y: 12 } });
  await expect(profile.locator(".section-map-wrap.expanded")).toBeVisible();
  await settled(page);
  await controls.getByRole("button", { name: "Hide map" }).click();
  await expect(profile.locator(".section-map-wrap.expanded")).toHaveCount(0);
});

test("a comment's time stays in one piece beside a long name", async ({ page }) => {
  await openRefined(page, "PostComments", "dated");
  const comment = page.locator(".comment", { hasText: "I bring the cups." });
  await expect(comment.locator("time")).toBeVisible();
  // Names of every length, so that the line ends inside the time for some of them.
  const lines = await comment.locator("strong").evaluate((strong) => {
    const name = strong.firstChild as Text;
    const time = strong.querySelector("time")!;
    return Array.from({ length: 60 }, (_, letters) => { name.data = "m".repeat(letters + 1); return time.getClientRects().length; });
  });
  expect(Math.max(...lines)).toBe(1);
});
