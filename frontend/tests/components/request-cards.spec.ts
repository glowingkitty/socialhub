import { expect, test, type Page } from "@playwright/test";
import { test as motionTest } from "../motion";

// "Says you've met" cards (docs/specs/invite-links.md): one square card at a time with the others
// peeking behind it, X left (silent reject), check right ("We've met"), drag with a tilt, arrow
// keys, "1 of N". The mixed stack with message requests: people-requests.spec.ts.

const actions = (page: Page) => page.evaluate(() => (window as unknown as { __requestActions?: string[] }).__requestActions ?? []);

async function drag(page: Page, dx: number, steps = 8) {
  const box = (await page.getByTestId("request-card").boundingBox())!;
  const x = box.x + box.width / 2, y = box.y + box.height / 2;
  await page.mouse.move(x, y);
  await page.mouse.down();
  for (let i = 1; i <= steps; i++) await page.mouse.move(x + (dx * i) / steps, y + 2);
  return { x, y };
}

test("the card shows the private name and photo, with the buttons outside it and 1 of N below", async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 664 });
  await page.goto("/dev/preview/RequestCards?chrome=0");
  await expect(page.getByRole("heading", { name: "Says you’ve met" })).toBeVisible();
  const card = page.getByTestId("request-card");
  await expect(card).toHaveAccessibleName(/Amina says you’ve met. Scanned your code./);
  await expect(card.locator(".request-photo")).toHaveAttribute("src", /amina|data:|\.(jpg|webp|png)/);
  const box = (await card.boundingBox())!;
  expect(Math.abs(box.width - box.height)).toBeLessThan(1);
  const reject = page.getByRole("button", { name: "Reject Amina" });
  const accept = page.getByRole("button", { name: "We’ve met: accept Amina" });
  const r = (await reject.boundingBox())!, a = (await accept.boundingBox())!;
  expect(r.x + r.width).toBeLessThanOrEqual(box.x);
  expect(a.x).toBeGreaterThanOrEqual(box.x + box.width);
  await expect(page.getByTestId("request-position")).toContainText("1 of 3");
  // No horizontal overflow on a phone.
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(390);
});

test("accept and reject by button, one card after the other, with the count going down", async ({ page }) => {
  await page.goto("/dev/preview/RequestCards?chrome=0");
  await page.getByRole("button", { name: "We’ve met: accept Amina" }).click();
  await expect(page.getByTestId("request-card")).toHaveAccessibleName(/^Mika/);
  await expect(page.getByTestId("request-position")).toContainText("1 of 2");
  await page.getByRole("button", { name: "Reject Mika" }).click();
  await expect(page.getByTestId("request-card")).toHaveAccessibleName(/^Sam/);
  await expect(page.getByTestId("request-position")).toHaveCount(0);
  await expect(page.getByRole("status")).toHaveText("Rejected Mika. You can undo this in Settings.");
  expect(await actions(page)).toEqual(["accept:r1", "reject:r2"]);
  // Without a photo the card shows the generated avatar of their key.
  await expect(page.getByTestId("request-card").locator(".request-photo")).toHaveAttribute("src", /^data:image\/svg/);
});

test("keyboard: Tab reaches both buttons and the card; arrows decide on the focused card", async ({ page }) => {
  await page.goto("/dev/preview/RequestCards?chrome=0");
  // Start at the X (what comes before it depends on the preview chrome), then Tab onwards.
  await page.getByRole("button", { name: "Reject Amina" }).focus();
  await expect(page.getByRole("button", { name: "Reject Amina" })).toBeFocused();
  await page.keyboard.press("Tab");
  await expect(page.getByTestId("request-card")).toBeFocused();
  await page.keyboard.press("Tab");
  await expect(page.getByRole("button", { name: "We’ve met: accept Amina" })).toBeFocused();
  await page.keyboard.press("Enter");
  await expect(page.getByTestId("request-card")).toHaveAccessibleName(/^Mika/);
  await page.getByTestId("request-card").focus();
  await page.keyboard.press("ArrowLeft");
  await expect(page.getByTestId("request-card")).toHaveAccessibleName(/^Sam/);
  await page.getByTestId("request-card").focus();
  await page.keyboard.press("ArrowRight");
  await expect(page.getByTestId("request-card")).toHaveCount(0);
  expect(await actions(page)).toEqual(["accept:r1", "reject:r2", "accept:r3"]);
});

test("swipe right accepts, swipe left rejects, a short drag springs back", async ({ page }) => {
  await page.goto("/dev/preview/RequestCards?chrome=0");
  await drag(page, 40);
  await page.mouse.up();
  await expect(page.getByTestId("request-card")).toHaveAccessibleName(/^Amina/);
  expect(await actions(page)).toEqual([]);
  await drag(page, 160);
  await page.mouse.up();
  await expect(page.getByTestId("request-card")).toHaveAccessibleName(/^Mika/);
  await drag(page, -160);
  await page.mouse.up();
  await expect(page.getByTestId("request-card")).toHaveAccessibleName(/^Sam/);
  expect(await actions(page)).toEqual(["accept:r1", "reject:r2"]);
});

test("a failed accept puts the card back and says so", async ({ page }) => {
  await page.goto("/dev/preview/RequestCards?chrome=0&variant=failing");
  await page.getByRole("button", { name: "We’ve met: accept Amina" }).click();
  await expect(page.getByRole("status")).toHaveText("That didn’t work. Try again.");
  await expect(page.getByTestId("request-card")).toHaveAccessibleName(/^Amina/);
});

motionTest("the card tilts while dragged and stays a card", { tag: "@motion" }, async ({ page }) => {
  await page.goto("/dev/preview/RequestCards?chrome=0");
  await drag(page, 70);
  // React renders pointer moves on a later tick: wait for the dragged frame, not the resting one.
  const tilt = () => page.getByTestId("request-card").evaluate((node) => {
    const [a, b] = getComputedStyle(node).transform.replace(/^matrix\(|\)$/g, "").split(",").map(Number);
    return (Math.atan2(b, a) * 180) / Math.PI;
  });
  await expect.poll(tilt).toBeGreaterThan(2);
  expect(await tilt()).toBeLessThan(15);
  await expect(page.locator(".request-stamp.accept")).toHaveCSS("opacity", "1");
  const box = (await page.getByTestId("request-card").boundingBox())!;
  expect(box.width).toBeLessThan(400);
  await page.mouse.up();
});
