import { expect, test, type Locator, type Page } from "@playwright/test";
import { mockPlaces } from "../contact-helpers";

async function pincher(page: Page) {
  const session = await page.context().newCDPSession(page);
  return async (target: Locator, opening: boolean) => {
    await target.evaluate((node) => node.scrollIntoView({ block: 'center', behavior: 'instant' }));
    const box = (await target.boundingBox())!;
    const x = Math.round(Math.max(60, Math.min(page.viewportSize()!.width - 60, box.x + box.width / 2)));
    const y = Math.round(Math.max(100, Math.min(page.viewportSize()!.height - 130, box.y + box.height / 2)));
    const points = (spread: number) => [{ x: x - spread, y, id: 1 }, { x: x + spread, y, id: 2 }];
    const start = opening ? 20 : 48;
    const end = opening ? 48 : 20;
    await session.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: points(start) });
    await session.send("Input.dispatchTouchEvent", { type: "touchMove", touchPoints: points(end) });
    await session.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
  };
}

test("open and close People, Events, Spaces and Chats with a pinch", async ({ page }) => {
  const pinch = await pincher(page);
  for (const [section, card, label] of [
    ["people", ".people-grid .profile-card", "Profile details"],
    ["events", "button.gathering, .item-card", "Event details"],
    ["spaces", "button.gathering, .item-card", "Space details"],
    ["chats", "button.chat-item", "Chat details"],
  ]) {
    await page.goto(`/#${section}`);
    const opener = page.locator(card).first();
    await pinch(opener, true);
    const detail = page.getByRole("region", { name: label });
    await expect(detail).toBeVisible();
    const box = (await detail.boundingBox())!;
    if (page.viewportSize()!.width >= 900) {
      expect(box.x).toBeGreaterThan(400);
      await expect(opener).toBeVisible();
    } else {
      expect(box.x).toBeLessThan(12);
      expect(box.width).toBeGreaterThan(page.viewportSize()!.width - 24);
    }
    await pinch(detail, false);
    await expect(detail).toHaveCount(0);
    await expect(opener).toBeVisible();
  }
  expect(await page.evaluate(() => visualViewport!.scale)).toBe(1);
});

test("page pinch and trackpad zoom stay the browser's outside the pinch surfaces", async ({ page }) => {
  // Marco, 29 Nov 2026: page zoom is never blocked (iphone-page-zoom.spec.ts); only the cards,
  // tiles and maps that own a pinch take one.
  await page.goto("/#people");
  await expect(page.locator(".people-grid .profile-card").first()).toBeVisible();
  const result = await page.evaluate(() => {
    const dispatch = (target: Element, event: Event) => target.dispatchEvent(event);
    const gesture = (type: string) => new Event(type, { bubbles: true, cancelable: true });
    const wheel = (ctrlKey: boolean) => new WheelEvent("wheel", { bubbles: true, cancelable: true, deltaY: -80, ctrlKey });
    const page = document.querySelector("header") ?? document.body;
    const card = document.querySelector(".people-grid .profile-card")!;
    return {
      regularWheel: dispatch(page, wheel(false)),
      pinchWheel: dispatch(page, wheel(true)),
      safari: ["gesturestart", "gesturechange", "gestureend"].map((kind) => dispatch(page, gesture(kind))),
      cardPinchWheel: dispatch(card, wheel(true)),
    };
  });
  expect(result).toEqual({ regularWheel: true, pinchWheel: true, safari: [true, true, true], cardPinchWheel: false });
});

test("pinching a fullscreen photo back to fit keeps it open and pinching below fit closes it", async ({ page }) => {
  await page.goto("/#posts");
  const pinch = await pincher(page);
  const photo = page.getByRole("button", { name: "Open photo fullscreen" }).first();
  await pinch(photo, true);
  const viewer = page.getByRole("dialog", { name: "Fullscreen post media" });
  const stage = viewer.getByRole("group", { name: "Fullscreen media surface" });
  // The opening pinch carries on: the viewer starts zoomed in (Marco, 29 Nov 2026).
  await expect.poll(() => stage.getAttribute("data-zoom").then(Number)).toBeGreaterThan(1.5);
  await pinch(stage, true);
  await expect.poll(() => stage.getAttribute("data-zoom").then(Number)).toBeGreaterThan(2);
  await pinch(stage, false);
  await pinch(stage, false);
  await expect(stage).toHaveAttribute("data-zoom", "1");
  await pinch(stage, false);
  await expect(viewer).toHaveCount(0);
  await expect(photo).toBeVisible();
});

test("trackpad pinch opens and closes a detail without changing the browser scale", async ({ page }) => {
  await page.goto("/#people");
  const card = page.locator(".profile-card").first();
  const detail = page.getByRole("region", { name: "Profile details" });
  const gesture = async (target: Locator, scale: number) => {
    const dispatch = (type: string) =>
      target.dispatchEvent(type, { bubbles: true, cancelable: true, scale });
    await dispatch("gesturestart");
    // Safari's non-standard event exposes scale as an event property.
    await target.evaluate((element, scale) => {
      element.dispatchEvent(Object.assign(new Event("gesturechange", { bubbles: true, cancelable: true }), { scale }));
    }, scale);
    await dispatch("gestureend");
  };
  await gesture(card, 1.6);
  await expect(detail).toBeVisible();
  await gesture(detail, 0.65);
  await expect(detail).toHaveCount(0);
});

test("a minimized Events or Spaces map expands when pinched", async ({ page }) => {
  await mockPlaces(page);
  const pinch = await pincher(page);
  for (const [section, label] of [["events", "Map of events"], ["spaces", "Map of spaces"]]) {
    await page.goto("about:blank");
    await page.goto("/#" + section);
    const map = page.getByRole("region", { name: label }).first();
    await expect(map).toHaveAttribute("data-pinch-expand", "true");
    await expect(map.getByRole("link", { name: "© OpenStreetMap contributors" })).toBeVisible();
    const mini = (await map.boundingBox())!.height;
    await pinch(map, true);
    await expect.poll(async () => (await map.boundingBox())?.height).toBeGreaterThan(mini + 100);
    await expect(map).not.toHaveAttribute("data-pinch-expand", "true");
    await expect(map.locator(".leaflet-control-zoom")).toBeVisible();
    await expect(map.locator(".leaflet-tile-loaded").first()).toBeVisible();
    expect(await page.evaluate(() => visualViewport!.scale)).toBe(1);
  }
});

test("fullscreen navigation slides the next item into view and supports scrolling and arrow keys", async ({ page }) => {
  await page.goto("/#posts");
  await page.getByRole("button", { name: "Open photo fullscreen" }).first().click();
  const viewer = page.getByRole("dialog", { name: "Fullscreen post media" });
  const stage = viewer.getByRole("group", { name: "Fullscreen media surface" });
  const original = await stage.locator(".viewer-media img").getAttribute("alt");
  await expect(viewer.getByRole("button", { name: "Next media" }).locator("svg")).toBeVisible();
  const rect = (await stage.boundingBox())!;
  await page.mouse.move(rect.width / 2, rect.height * .68);
  await page.mouse.down();
  await page.mouse.move(rect.width / 2, rect.height * .41, { steps: 8 });
  await expect(stage.locator(".viewer-reel")).toHaveAttribute("data-axis", "vertical");
  const next = (await stage.locator(".viewer-neighbor.next").boundingBox())!;
  expect(next.y).toBeLessThan(rect.height);
  expect(next.y).toBeGreaterThan(0);
  await page.mouse.up();
  await expect(viewer.getByRole("button", { name: "Previous media" }).locator("svg")).toBeVisible();
  await page.keyboard.press("ArrowUp");
  await expect(stage.locator(".viewer-media img")).toHaveAttribute("alt", original!);
  await page.mouse.move(rect.width / 2, rect.height * .45);
  await page.mouse.wheel(0, 110);
  await expect(viewer.getByRole("button", { name: "Previous media" })).toBeVisible();
});

test("pinching inward fits twice as many People cards in each row", async ({ page }) => {
  await page.goto("/#people");
  const card = page.locator(".people-grid .profile-card").first();
  const regular = (await card.boundingBox())!.width;
  const pinch = await pincher(page);
  await pinch(card, false);
  await expect(page.locator(".people-overview")).toHaveAttribute("data-people-density", "compact");
  const compact = (await card.boundingBox())!;
  expect(compact.width / regular).toBeCloseTo(.5, 1);
  expect(compact.height).toBeCloseTo(compact.width, 0);
  await pinch(card, true);
  await expect(page.locator(".people-overview")).toHaveAttribute("data-people-density", "regular");
  await expect(page.getByRole("region", { name: "Profile details" })).toHaveCount(0);
});

test("pinching the profile circle or the background opens them full screen like a tap", async ({ page }) => {
  // Marco, 7 Dec 2026: a pinch on the profile picture circle opens it exactly like a tap, and
  // the background opens the same way by tap and by pinch, zoomed (docs/specs/profile-images.md).
  const pinch = await pincher(page);
  await page.goto("/#people");
  await page.locator(".people-grid .profile-card").first().click();
  const details = page.getByRole("region", { name: "Profile details" });
  for (const [control, label] of [
    [".portrait-edit", "Profile picture"],
    [".header-bg-edit", "Profile background"],
  ]) {
    const opener = details.locator(control);
    await expect(opener).toHaveAttribute("data-pinch-open");
    await pinch(opener, true);
    const viewer = page.getByRole("dialog", { name: label });
    await expect(viewer).toBeVisible();
    await viewer.getByRole("button", { name: "Close", exact: true }).click();
    await expect(viewer).toHaveCount(0);
    // The same viewer by tap.
    await opener.click();
    await expect(viewer).toBeVisible();
    await viewer.getByRole("button", { name: "Close", exact: true }).click();
    await expect(viewer).toHaveCount(0);
  }
  // A trackpad pinch (Ctrl + wheel in Chromium) opens it too.
  await details.locator(".portrait-edit").evaluate((el) => {
    for (let i = 0; i < 3; i++) el.dispatchEvent(new WheelEvent("wheel", { bubbles: true, cancelable: true, deltaY: -40, ctrlKey: true }));
  });
  await expect(page.getByRole("dialog", { name: "Profile picture" })).toBeVisible();
});
