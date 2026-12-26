import { expect, test } from "@playwright/test";
import { beginScrollGesture, endScrollGesture } from "../scroll-gesture";
import { openRefined } from "../refined";

const wide = (page: import("@playwright/test").Page) => page.viewportSize()!.width >= 700;

test("top bar: menu or back on the left, Share joined to the own picture", async ({ page }) => {
  await openRefined(page, "TopBar");
  expect(await page.getByRole("button", { name: "Open menu" }).boundingBox()).toMatchObject({ width: 48, height: 48, x: wide(page) ? 24 : 16 });
  const share = (await page.getByRole("button", { name: "Share your profile" }).boundingBox())!;
  const own = (await page.getByRole("button", { name: "Your profile", exact: true }).boundingBox())!;
  expect(own).toMatchObject({ width: 60, height: 60 });
  expect(share.x + share.width - own.x).toBe(14);
  await openRefined(page, "TopBar", "back");
  await expect(page.getByRole("button", { name: "Back to People" })).toHaveText("People");
  await expect(page.getByRole("button", { name: "Open menu" })).toHaveCount(0);
});

test("your own profile keeps the top bar: Share and your picture work there", async ({ page }) => {
  await page.goto("/?design=refined#posts");
  const bar = page.locator(".top-bar");
  const share = bar.getByRole("button", { name: "Share your profile" });
  const own = bar.getByRole("button", { name: "Your profile", exact: true });
  await expect(own).toBeVisible();
  await own.click();
  const profile = page.getByRole("region", { name: "Profile details" });
  await expect(profile).toBeVisible();
  await expect(own).toHaveAttribute("aria-expanded", "true");
  // Same size, still joined, at the right end of the bar (on wide screens the bar is as wide as the list).
  const [button, picture, whole] = [(await share.boundingBox())!, (await own.boundingBox())!, (await bar.boundingBox())!];
  expect([button.width, picture.width, button.x + button.width - picture.x]).toEqual([72, 60, 14]);
  expect(whole.x + whole.width - picture.x - picture.width).toBe(wide(page) ? 20 : 12);
  await expect(page.getByRole("button", { name: "Share your profile" })).toHaveCount(1);
  // Both can be pressed: your picture leaves you there, Share opens your code and comes back.
  await own.click();
  await expect(profile).toBeVisible();
  await share.click();
  const close = page.getByRole("button", { name: "Close share profile" });
  await expect(close).toHaveAccessibleDescription("Back to Profile");
  await close.click();
  await expect(profile).toBeVisible();
});

test("the shell's bars sit where the boards draw them", async ({ page }) => {
  await page.goto("/events?design=refined&theme=dark");
  const nav = page.getByRole("navigation", { name: "Main navigation" });
  await expect(nav).toBeVisible();
  const { width, height } = page.viewportSize()!;
  const box = (await nav.boundingBox())!;
  expect(box.height).toBe(64);
  expect(box.width).toBe(wide(page) ? 420 : width - 32);
  expect(height - box.y - box.height).toBe(wide(page) ? 20 : 16);
  await expect(nav).toHaveCSS("backdrop-filter", "none");
  const pill = (await page.locator(".view-pill").boundingBox())!;
  expect(pill).toMatchObject({ x: wide(page) ? 24 : 16, width: 148, height: 48 });
  const add = (await page.locator(".add-fab").boundingBox())!;
  expect(add).toMatchObject({ x: width - (wide(page) ? 24 : 16) - 56, width: 56, height: 56 });
  // The view buttons and the add button share one line.
  expect(pill.y + pill.height / 2).toBe(add.y + add.height / 2);
});

test("moving a list makes the view buttons small, whichever way, and standing still brings them back", async ({ page }) => {
  test.skip(wide(page), "phone layout");
  await page.goto("/events?design=refined&theme=dark");
  const pill = page.locator(".view-pill");
  await expect(page.locator(".item-card").first()).toBeVisible();
  await beginScrollGesture(page, 300);
  await expect(pill).toHaveAttribute("data-collapsed", "true");
  await expect.poll(async () => (await pill.boundingBox())!.width).toBe(44);
  expect((await pill.boundingBox())!.x).toBe(0);
  const restore = page.getByRole("button", { name: "Show controls" });
  await expect(restore).toBeVisible();
  await endScrollGesture(page);
  await expect(pill).not.toHaveAttribute("data-collapsed");
  await beginScrollGesture(page, -100);
  await expect(pill).toHaveAttribute("data-collapsed", "true");
  await restore.focus();
  await page.keyboard.press("Enter");
  await expect(page.getByRole("button", { name: "Search and filter" })).toBeFocused();
});

test("sheet: colour from the picture, one main button, dimmed without blur", async ({ page }) => {
  await openRefined(page, "BottomSheet", "picture");
  const sheet = page.getByRole("dialog", { name: "Post later" });
  await expect(sheet).toBeVisible();
  const box = (await sheet.boundingBox())!;
  const { width, height } = page.viewportSize()!;
  expect(box.width).toBe(wide(page) ? 480 : width);
  expect(Math.round(height - box.y - box.height)).toBe(wide(page) ? 24 : 0);
  expect(Math.abs(box.x + box.width / 2 - width / 2)).toBeLessThan(1);
  await expect(sheet).toHaveCSS("border-top-left-radius", "36px");
  expect((await sheet.locator(".bottom-sheet-picture").boundingBox())!.height).toBe(180);
  expect(await sheet.evaluate((node) => getComputedStyle(node, "::backdrop").backdropFilter)).toBe("none");
  expect(await sheet.evaluate((node) => getComputedStyle(node, "::backdrop").backgroundColor)).toBe("rgba(8, 5, 3, 0.5)");
  expect((await sheet.getByRole("button", { name: "Set time" }).boundingBox())!.height).toBe(56);
  await page.evaluate(() => document.addEventListener("preview-action", (event) => { document.body.dataset.action = (event as CustomEvent).detail; }));
  await page.keyboard.press("Escape");
  await expect(page.locator("body")).toHaveAttribute("data-action", "close");
});

test("section row: the open one is centred with a line as long as its title", async ({ page }) => {
  for (const [variant, name] of [["", "Posts"], ["middle", "Both met"], ["last", "Projects"]]) {
    await openRefined(page, "ProfileSections", variant);
    const tab = page.getByRole("tab", { name });
    await expect(tab).toHaveAttribute("aria-selected", "true");
    const centre = page.viewportSize()!.width / 2;
    const middle = async (selector: string) => {
      const box = (await page.locator(selector).boundingBox())!;
      return box.x + box.width / 2;
    };
    await expect.poll(async () => Math.abs(await middle("[role=tab][aria-selected=true]") - centre)).toBeLessThan(1.5);
    await expect.poll(async () => Math.abs(await middle(".profile-sections-line") - centre)).toBeLessThan(1.5);
    const title = (await tab.locator(".profile-section-title").boundingBox())!;
    expect(Math.abs((await page.locator(".profile-sections-line").boundingBox())!.width - title.width)).toBeLessThan(2);
  }
  await page.evaluate(() => document.addEventListener("preview-action", (event) => { document.body.dataset.action = (event as CustomEvent).detail; }));
  await page.getByRole("tab", { name: "Projects" }).focus();
  await page.keyboard.press("ArrowLeft");
  await expect(page.locator("body")).toHaveAttribute("data-action", "Events");
});

test("iPad and split view: the buttons line up with the bar, or sit above it", async ({ page }) => {
  await page.setViewportSize({ width: 820, height: 1180 });
  await page.goto("/posts?design=refined&theme=dark");
  const nav = page.getByRole("navigation", { name: "Main navigation" });
  await expect(nav).toBeVisible();
  const at = async (selector: string) => (await page.locator(selector).boundingBox())!;
  let bar = (await nav.boundingBox())!, pill = await at(".app-shell > .view-pill"), add = await at(".add-fab");
  expect(pill.x + pill.width).toBeLessThan(bar.x);
  expect(bar.x + bar.width).toBeLessThan(add.x);
  expect(add.y + add.height / 2).toBe(bar.y + bar.height / 2);
  expect(820 - add.x - add.width).toBe(24);
  await page.setViewportSize({ width: 1440, height: 900 });
  await page.goto("/people?design=refined&theme=dark");
  await page.locator(".profile-card").first().click();
  await expect(page.locator(".app-shell.context-open")).toBeVisible();
  await expect.poll(async () => (await nav.boundingBox())!.width).toBe(376);
  bar = (await nav.boundingBox())!; pill = await at(".app-shell > .view-pill"); add = await at(".add-fab");
  expect(bar.x).toBe(12);
  expect(pill.y + pill.height).toBeLessThan(bar.y);
  expect(add.x + add.width).toBe(384);
  expect(add.y + add.height / 2).toBe(pill.y + pill.height / 2);
});

test("list headings carry their round icon", async ({ page }) => {
  await page.goto("/events?design=refined&theme=dark");
  const mine = page.getByRole("heading", { name: "You’re going" });
  await expect(mine.locator('[data-lucide="calendar-check"]')).toBeVisible();
  await expect(page.getByRole("heading", { name: "Events nearby Berlin" }).locator('[data-lucide="map-pin"]')).toBeVisible();
  expect(await mine.locator(".section-glyph").boundingBox()).toMatchObject({ width: 44, height: 44 });
});

test("an open item: back on phone and upright tablet, a round close button beside the list", async ({ page }) => {
  await page.goto("/people?design=refined&theme=dark");
  await page.locator(".profile-card").first().click();
  const back = page.getByRole("button", { name: /^Back to/ });
  await expect(back).toBeVisible();
  const beside = page.viewportSize()!.width >= 900;
  await expect(back.locator('[data-lucide="x"]')).toBeVisible({ visible: beside });
  if (!beside) {
    await expect(back).toContainText("People");
    await expect(back).toHaveCSS("background-color", "rgb(36, 27, 23)");
    return expect((await back.boundingBox())!.height).toBe(44);
  }
  expect(await back.boundingBox()).toMatchObject({ width: 44, height: 44 });
  // The boards' split: a 400px list, then the item 16px from the window's edges.
  const { width, height } = page.viewportSize()!;
  const pane = page.locator(".context-pane");
  await expect.poll(async () => pane.boundingBox()).toEqual({ x: 400, y: 16, width: width - 416, height: height - 32 });
  // Nothing in the list reaches under the open item.
  const reply = (await page.locator(".request-action.accept").boundingBox())!;
  expect(reply.x + reply.width).toBeLessThanOrEqual(400);
  await back.click();
  await expect(back).toHaveCount(0);
});

test("the list fades into the page behind the bar, and is clear once the bar has left", async ({ page }) => {
  await page.goto("/posts?design=refined&theme=dark");
  await expect(page.locator(".post-card").first()).toBeVisible();
  const fade = () => page.locator(".app-shell").evaluate((shell) => {
    const style = getComputedStyle(shell, "::after");
    return { height: style.height, bottom: style.bottom, image: style.backgroundImage, opacity: style.opacity, taps: style.pointerEvents };
  });
  // Ends in the page's own colour (dark: #15100d), so nothing shows a second edge.
  expect(await fade()).toEqual({ height: wide(page) ? "140px" : "176px", bottom: "0px",
    image: "linear-gradient(rgba(0, 0, 0, 0), rgb(21, 16, 13) 72%)", opacity: "1", taps: "none" });
  await beginScrollGesture(page, 400);
  await expect(page.locator(".app-shell")).toHaveAttribute("data-chrome-hidden", "true");
  await expect.poll(async () => (await fade()).opacity).toBe("0");
});

test("an opened profile: its one filter button moves with the page, back is there again at rest", async ({ page }) => {
  test.skip(wide(page), "phone layout");
  await page.goto("/?design=refined&panel=profile:lena&person=lena#people");
  const pane = page.locator("#context-pane");
  const back = pane.getByRole("button", { name: "Back to people" });
  await expect(back).toBeVisible();
  await expect(pane.getByRole("button", { name: "Search and filter" })).toBeVisible();
  await beginScrollGesture(page, 500, pane);
  await expect(page.locator(".app-shell")).toHaveAttribute("data-chrome-hidden", "true");
  await expect(pane.locator(".view-pill")).toHaveCount(0);
  await endScrollGesture(page);
  await expect(back).toBeInViewport({ ratio: 1 });
  await expect(page.locator(".app-shell")).not.toHaveAttribute("data-chrome-hidden");
});

test("an opened profile keeps the shell's margins: no view buttons over the page, add button on the bar's middle line", async ({ page }) => {
  await page.goto("/?design=refined#posts");
  await page.getByRole("button", { name: "Your profile", exact: true }).click();
  const pane = page.locator("#context-pane");
  const add = pane.getByRole("button", { name: "Create post", exact: true });
  await expect(add).toBeVisible();
  const { width } = page.viewportSize()!;
  if (wide(page)) {
    const middle = async (part: typeof add) => { const box = (await part.boundingBox())!; return box.y + box.height / 2; };
    const nav = page.getByRole("navigation", { name: "Main navigation" });
    await expect.poll(async () => Math.abs(await middle(add) - await middle(nav))).toBeLessThan(1);
  } else {
    await expect(pane.locator(".view-pill")).toHaveCount(0);
    await expect.poll(async () => { const box = (await add.boundingBox())!; return width - box.x - box.width; }).toBe(16);
  }
});

test("spaces and events stand at the same margin", async ({ page }) => {
  const left: number[] = [];
  for (const route of ["events", "spaces"]) {
    await page.goto(`/${route}?design=refined`);
    const card = page.locator(".item-card").first();
    await expect(card).toBeVisible();
    left.push((await card.boundingBox())!.x);
  }
  expect(left).toEqual(Array(2).fill(wide(page) ? 80 : 16));
});
