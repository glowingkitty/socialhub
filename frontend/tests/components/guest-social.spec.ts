import { expect, test } from "../motion";
import { openSettings } from '../settings';

// In-app banners, the pending-requests row, the consent form and the legal pages, in bare
// previews and the fixture app. The real two-browser flow is tests/real/guest-connect.spec.ts.

test("banners stack in a polite live region and open, dismiss and swipe away", async ({ page }) => {
  await page.clock.install();
  await page.goto("/dev/preview/NotificationBanner?chrome=0&variant=stack");
  const region = page.getByRole("region", { name: "Notifications" });
  await expect(region.locator(".notification-banner").first()).toBeVisible();
  await page.clock.pauseAt(Date.now() + 1000);
  await expect(region).toHaveAttribute("aria-live", "polite");
  await expect(region.locator(".notification-banner")).toHaveCount(3);
  await expect(region.getByRole("button", { name: /Connection request: river_jo wants to connect/ })).toBeVisible();
  // Inside the safe area at the top, never wider than the viewport.
  const box = (await region.boundingBox())!;
  expect(box.y).toBeGreaterThanOrEqual(0);
  expect(box.y).toBeLessThan(40);
  expect(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBe(true);
  await region.getByRole("button", { name: "Dismiss notification" }).first().click();
  await expect(region.locator(".notification-banner")).toHaveCount(2);
  // Swipe up dismisses.
  const banner = region.locator(".notification-banner").first();
  const b = (await banner.boundingBox())!;
  await page.mouse.move(b.x + b.width / 2, b.y + b.height / 2);
  await page.mouse.down();
  await page.mouse.move(b.x + b.width / 2, b.y + b.height / 2 - 60, { steps: 4 });
  await page.mouse.up();
  await expect(region.locator(".notification-banner")).toHaveCount(1);
});

test("banners leave after five seconds unless hovered", async ({ page }) => {
  await page.clock.install();
  await page.goto("/dev/preview/NotificationBanner?chrome=0&variant=request");
  const banner = page.locator(".notification-banner");
  await expect(banner).toHaveCount(1);
  await page.clock.pauseAt(Date.now() + 1000);
  await banner.hover();
  await page.clock.runFor(8000);
  await expect(banner).toHaveCount(1);
  await page.mouse.move(5, 800);
  await page.clock.runFor(5200);
  await expect(banner).toHaveCount(0);
});

test("banners slide in from the top with full motion", { tag: "@motion" }, async ({ page }) => {
  await page.goto("/dev/preview/NotificationBanner?chrome=0&variant=request");
  const start = await page.locator(".notification-banner").evaluate((element) => element.getAnimations().length);
  expect(start).toBeGreaterThan(0);
});

test("pending requests stay one slim row and open Accept and Decline", async ({ page }) => {
  await page.goto("/dev/preview/PendingRequests?chrome=0");
  const row = page.getByRole("button", { name: "3 people want to connect" });
  await expect(row).toBeVisible();
  expect((await row.boundingBox())!.height).toBeLessThanOrEqual(56);
  await expect(row.locator(".pending-avatar")).toHaveCount(3);
  await row.click();
  const sheet = page.getByRole("dialog", { name: "Connection requests" });
  await expect(sheet.getByRole("button", { name: "Accept river_jo" })).toBeVisible();
  await expect(sheet.getByRole("button", { name: "Decline river_jo" })).toBeVisible();
  await sheet.getByRole("button", { name: "Accept river_jo" }).click();
  await expect(sheet.getByRole("status")).toHaveText("Connected with river_jo.");
});

test("requests without a photo show each person's generated avatar, the same in the row and the list", async ({ page }) => {
  // docs/specs/generated-avatars.md: no photo → the identicon of the person's key (here the
  // stand-in key of their person id), with the name beside it (colour is never the only cue).
  await page.goto("/dev/preview/PendingRequests?chrome=0");
  const row = page.getByRole("button", { name: "3 people want to connect" });
  await expect(row.locator(".pending-avatar img")).toHaveCount(3);
  const rowSources = await row.locator(".pending-avatar img").evaluateAll((images) => images.map((image) => image.getAttribute("src")!));
  expect(rowSources).toHaveLength(3);
  for (const src of rowSources) expect(src).toMatch(/^data:image\/svg\+xml;charset=utf-8,.*generated-v1/);
  expect(new Set(rowSources).size, "different people, different avatars").toBe(3);
  await row.click();
  const sheet = page.getByRole("dialog", { name: "Connection requests" });
  await expect(sheet.locator(".pending-avatar img")).toHaveCount(3);
  const listSources = await sheet.locator(".pending-avatar img").evaluateAll((images) => images.map((image) => image.getAttribute("src")!));
  expect(listSources, "the same person draws the same avatar everywhere").toEqual(rowSources);
  await expect(sheet.locator(".pending-name")).toHaveText(["river_jo", "mika_42", "sam"]);
});

test("tapping a request banner opens the list on an already open People page", async ({ page }) => {
  await page.goto("/dev/preview/PendingRequests?chrome=0&variant=one");
  await expect(page.getByRole("dialog", { name: "Connection requests" })).toHaveCount(0);
  await page.goto("/dev/preview/PendingRequests?chrome=0&variant=one&props=" + encodeURIComponent(JSON.stringify({ initiallyOpen: true })));
  await expect(page.getByRole("dialog", { name: "Connection requests" })).toBeVisible();
});

test("one request names the person", async ({ page }) => {
  await page.goto("/dev/preview/PendingRequests?chrome=0&variant=one");
  await expect(page.getByRole("button", { name: "river_jo wants to connect" })).toBeVisible();
});

test("the guest sheet asks only for the name and the consent checkbox, with links to both documents", async ({ page }) => {
  await page.goto("/dev/preview/LocalProfileForm?chrome=0");
  const form = page.locator("form.local-profile-form");
  // Guests have no public username (30 Nov 2026): one text field, the private name.
  await expect(form.getByRole("textbox")).toHaveCount(1);
  await expect(form.getByRole("textbox", { name: "Username" })).toHaveCount(0);
  await form.getByRole("button", { name: "Continue" }).click();
  await expect(form.getByText("Add the name you introduce yourself with.")).toBeVisible();
  await expect(form.getByText("Accept the Terms of Use and the Privacy Policy to continue.")).toBeVisible();
  const name = form.getByRole("textbox", { name: "Your name" });
  await expect(name).toHaveAttribute("placeholder", "e.g. Marco");
  // Typed as is (no username normalisation).
  await name.fill("Ari Lee");
  await expect(name).toHaveValue("Ari Lee");
  await expect(form.getByText("How you introduce yourself. People you connect with see it, end-to-end encrypted.")).toBeVisible();
  await form.getByRole("link", { name: "Terms of Use" }).click();
  const terms = page.getByRole("dialog", { name: "Terms of Use" });
  await expect(terms.getByText("DRAFT for legal review. Not legal advice. Not yet in force.")).toBeVisible();
  await terms.getByRole("button", { name: "Close Terms of Use" }).click();
  await form.getByRole("link", { name: "Privacy Policy" }).click();
  await expect(page.getByRole("dialog", { name: "Privacy Policy" }).getByRole("heading", { name: "Privacy Policy", level: 1 })).toBeVisible();
});

test("Terms of Use and Privacy Policy are pages and in the settings menu", async ({ page }) => {
  await page.goto("/legal/terms");
  await expect(page.getByRole("heading", { name: "Terms of Use", level: 1 })).toBeVisible();
  await expect(page.getByText("Version: 2026-11-29-draft")).toBeVisible();
  await page.getByRole("link", { name: "Privacy Policy" }).click();
  await expect(page.getByRole("heading", { name: "Privacy Policy", level: 1 })).toBeVisible();
  expect(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBe(true);
  await page.goto("/#people");
  await openSettings(page, "Legal");
  await page.getByRole("link", { name: "Privacy Policy" }).click();
  await expect(page.getByRole("dialog", { name: "Privacy Policy" })).toBeVisible();
});
