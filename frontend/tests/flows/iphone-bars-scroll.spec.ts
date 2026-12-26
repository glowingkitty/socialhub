import type { Page } from "@playwright/test";
import { expect, test } from "../refined";

/**
 * One rule for every bar and round button: they leave while the page is moving and come back when it
 * stands still (Marco, 25 Dec 2026). WebKit has no way to send a real finger, so the finger and the
 * momentum after it are played frame by frame; Chromium scrolls with its own real touch gestures.
 */
const SCREENS: [string, string][] = [
  ["People", "/#people"], ["Posts", "/#posts"], ["Events", "/#events"], ["Spaces", "/#communities"],
  ["an opened person", "/?panel=profile:lena&person=lena#posts"],
  ["an opened own post", "/?panel=post:my-workbench-update#posts"],
  ["an opened event", "/?panel=event:crafting#events"],
];

interface Frame { at: number; y: number; hidden: boolean; pill: boolean | null }
interface Swipe {
  /** Pixels per frame while the finger is down, one entry per frame. */
  finger: number[];
  /** Speed at which the finger lets go. */
  momentum?: number;
  /** The page is busy for this long, in the middle of the momentum. */
  stall?: number;
  /** The finger's element leaves the page while it is down (a list that renders again). */
  replaced?: boolean;
  /** A single move of the page itself, without a finger. */
  jump?: number;
  after?: number;
}

/** Plays a swipe and notes, in every frame, where the page is and what is shown. */
const play = (page: Page, swipe: Swipe) => page.evaluate(async ({ finger, momentum = 0, stall = 0, replaced, jump, after = 700 }) => {
  const pane = document.querySelector<HTMLElement>("#context-pane");
  const surface = pane ?? document.querySelector<HTMLElement>("#main-content")!;
  const frames: Frame[] = [];
  const position = () => Math.round(pane ? pane.scrollTop : window.scrollY);
  const frame = () => new Promise<void>((resolve) => requestAnimationFrame(() => {
    const pill = document.querySelector(".app-shell > .view-pill");
    frames.push({ at: performance.now(), y: position(), hidden: document.querySelector(".app-shell")!.hasAttribute("data-chrome-hidden"),
      pill: pane || !pill ? null : pill.hasAttribute("data-collapsed") });
    resolve();
  }));
  const move = (by: number) => (pane ?? window).scrollBy({ top: by, behavior: "instant" });
  let target: HTMLElement = surface;
  if (replaced) target = surface.appendChild(document.createElement("i"));
  let fingerY = 400;
  // WebKit lets no script build a Touch: the event carries what a finger's event does.
  const touch = (type: string, down: boolean) => {
    const point = { identifier: 1, target, clientX: 190, clientY: fingerY, pageX: 190, pageY: fingerY };
    target.dispatchEvent(Object.defineProperties(new Event(type, { bubbles: true }), { touches: { value: down ? [point] : [] }, targetTouches: { value: down ? [point] : [] }, changedTouches: { value: [point] } }));
  };
  await frame();
  if (jump) move(jump);
  if (finger.length) {
    touch("touchstart", true);
    for (const by of finger) { fingerY -= by; touch("touchmove", true); move(by); await frame(); }
    if (replaced) target.remove();
    touch("touchend", false);
  }
  let speed = momentum, busy = stall;
  while (Math.abs(speed) >= .5) {
    move(speed);
    speed *= .95;
    if (busy && Math.abs(speed) < Math.abs(momentum) / 2) { const until = performance.now() + busy; while (performance.now() < until); busy = 0; }
    await frame();
  }
  const until = performance.now() + after;
  while (performance.now() < until) await frame();
  return frames;
}, swipe);

/** Notes the same while the browser itself does the scrolling. */
async function watch(page: Page, act: () => Promise<unknown>, rest = 1500) {
  await page.evaluate(() => {
    const frames: Frame[] = (window as unknown as { seen: Frame[] }).seen = [];
    const note = () => {
      if ((window as unknown as { seen: Frame[] }).seen !== frames) return;
      const shell = document.querySelector(".app-shell"), pane = document.querySelector("#context-pane"), pill = document.querySelector(".app-shell > .view-pill");
      if (!shell) { setTimeout(note, 16); return; }
      frames.push({ at: performance.now(), y: Math.round(pane && innerWidth < 900 ? pane.scrollTop : window.scrollY), hidden: shell.hasAttribute("data-chrome-hidden"),
        pill: pane || !pill ? null : pill.hasAttribute("data-collapsed") });
      setTimeout(note, 16);
    };
    note();
  });
  await act();
  await page.waitForTimeout(rest);
  return page.evaluate(() => { const { seen } = window as unknown as { seen: Frame[] }; (window as unknown as { seen: Frame[] }).seen = []; return seen; });
}
const times = (count: number, by: number) => Array.from({ length: count }, () => by);
/** Frames between the first real movement and the last one. */
function moving(frames: Frame[]) {
  const first = frames.findIndex(({ y }) => Math.abs(y - frames[0].y) > 24);
  let last = frames.length - 1;
  while (last > 0 && frames[last].y === frames[last - 1].y) last--;
  return frames.slice(first + 2, last);
}
function follows(frames: Frame[], what: string) {
  const during = moving(frames);
  expect(during.length, `${what}: the page moved`).toBeGreaterThan(3);
  expect(during.filter(({ hidden }) => !hidden).length, `${what}: the bars are away in every frame of the movement`).toBe(0);
  const end = frames.at(-1)!;
  expect(end.hidden, `${what}: they are back at rest`).toBe(false);
  for (const { hidden, pill } of frames) if (pill !== null) expect(pill, `${what}: the round buttons go with the bars`).toBe(hidden);
}
const never = (frames: Frame[], what: string) => expect(frames.some(({ hidden, pill }) => hidden || pill), what).toBe(false);

for (const height of [664, 844]) test.describe(`390 × ${height}`, () => {
  test.use({ viewport: { width: 390, height }, hasTouch: true });
  for (const [name, url] of SCREENS) test(`${name}: the bars leave while it moves and are back when it stands still`, async ({ page }) => {
    test.setTimeout(120_000);
    await page.goto(url);
    await expect(page.locator(".app-shell .bottom-nav, .app-shell .nav-position").first()).toBeVisible();
    if (url.includes("panel=")) await expect(page.locator("#context-pane")).toBeVisible();
    await page.waitForTimeout(600);
    // Room to move on every page, also where the demo has little to show.
    await page.evaluate(() => {
      const room = document.createElement("div");
      room.style.height = "9000px";
      (document.querySelector("#context-pane") ?? document.querySelector("#main-content")!).append(room);
    });

    follows(await play(page, { finger: times(70, 2) }), "slowly");
    follows(await play(page, { finger: times(8, 30), momentum: 40 }), "fast, with momentum");
    follows(await play(page, { finger: times(8, 30), momentum: 40, stall: 450 }), "momentum while the page is busy");
    follows(await play(page, { finger: [...times(15, 20), ...times(15, -14)] }), "another direction under the finger");
    follows(await play(page, { finger: times(12, 20), replaced: true }), "the touched card was replaced");
    // A slow finger that rests and goes on.
    follows(await play(page, { finger: [...times(10, 10), ...times(40, 0), ...times(10, 10)] }), "a finger that rests in between");

    never(await play(page, { finger: [], jump: 3 }), "Safari's own bars change size");
    never(await play(page, { finger: [], jump: 180 }), "a picture above finished loading");

    // The top and the end: the page stops there although the momentum goes on.
    for (const [edge, by] of [["top", -60], ["end", 60]] as const) {
      await page.evaluate((down) => { const pane = document.querySelector("#context-pane"); (pane ?? window).scrollTo({ top: down ? 1e6 : 700, behavior: "instant" }); if (down) (pane ?? window).scrollBy({ top: -700, behavior: "instant" }); }, by > 0);
      await page.waitForTimeout(300);
      follows(await play(page, { finger: times(6, by / 2), momentum: by }), `to the ${edge}`);
      // Pulling on at the top of People opens where you are: that has its own page.
      if (name !== "People" || edge === "end") never(await play(page, { finger: times(6, by / 2), momentum: by }), `already at the ${edge}`);
    }
  });

  test("an open chat keeps its bars", async ({ page }) => {
    await page.goto("/?panel=chat:lena#chats");
    await expect(page.locator("#context-pane")).toBeVisible();
    never(await play(page, { finger: times(20, -20), momentum: -30 }), "chat");
  });

  // Closing brings the list to that post. The app moves the page there, nobody scrolls: the bars stay (Marco, 26 Dec 2026).
  test("closing an opened post leaves the bars where they are", async ({ page }) => {
    const spaces = page.locator(".nav-position").getByText("Spaces", { exact: true });
    for (const visit of ["the post", "its comments"]) {
      await page.goto("/#people");
      await page.locator(".nav-position").getByText("Posts", { exact: true }).click();
      const photo = page.getByRole("button", { name: "Open photo fullscreen" }).first();
      await expect(photo).toBeVisible();
      // Only its upper part is in view, so closing has to move the list.
      await photo.evaluate((node) => scrollBy(0, node.getBoundingClientRect().top - innerHeight + 175));
      await page.waitForTimeout(500);
      const from = await page.evaluate(() => scrollY);
      await photo.evaluate((node: HTMLElement) => node.click());
      const close = page.getByRole("button", { name: "Close fullscreen media" });
      if (visit === "its comments") {
        await page.getByRole("button", { name: "Show comments" }).click();
        await page.getByRole("button", { name: "Close comments" }).click();
      }
      const frames = await watch(page, () => close.click(), 1500);
      await expect(close).toHaveCount(0);
      expect(frames.at(-1)!.y - from, "the app moved the list to that post").toBeGreaterThan(24);
      never(frames, `${visit} closed`);
      await expect(spaces).toBeInViewport({ ratio: 1 });
      await spaces.click();
      await expect(page).toHaveURL(/#communities/);
    }
  });

  test("a real finger with momentum (Chromium)", async ({ page, browserName }) => {
    test.skip(browserName !== "chromium", "Only Chromium can send a real touch gesture.");
    test.setTimeout(180_000);
    const cdp = await page.context().newCDPSession(page);
    for (const [name, url] of SCREENS) {
      await page.goto(url);
      await expect(page.locator(".app-shell .nav-position")).toBeVisible();
      await page.waitForTimeout(700);
      const frames = await watch(page, () => cdp.send("Input.synthesizeScrollGesture", { x: 195, y: height - 200, yDistance: -350, speed: 1600, gestureSourceType: "touch", preventFling: false }), 3000);
      if (Math.abs(frames.at(-1)!.y - frames[0].y) < 60) { test.info().annotations.push({ type: "short", description: name }); continue; }
      follows(frames, `${name}, real finger`);
    }
  });
});

test("laptop: the wheel hides them, standing still brings them back", async ({ page }, info) => {
  test.skip(info.project.name === "iphone-webkit", "No wheel there.");
  test.setTimeout(90_000);
  await page.setViewportSize({ width: 1440, height: 900 });
  for (const section of ["people", "posts", "events", "communities"]) {
    await page.goto(`/#${section}`);
    await expect(page.locator(".app-shell > .view-pill")).toBeVisible();
    await page.waitForTimeout(500);
    await page.mouse.move(720, 450);
    const frames = await watch(page, async () => { for (let turn = 0; turn < 12; turn++) { await page.mouse.wheel(0, 40); await page.waitForTimeout(30); } });
    expect(frames.some(({ hidden, pill }) => hidden && pill), `${section}: away`).toBe(true);
    expect(frames.at(-1), `${section}: back`).toMatchObject({ hidden: false, pill: false });
  }
});
