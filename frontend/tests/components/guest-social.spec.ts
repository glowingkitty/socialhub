import { expect, test } from "../motion";
import { openSettings } from '../settings';

// In-app banners, the consent form and the legal pages, in bare
// previews and the fixture app. The real two-browser flow is tests/real/guest-connect.spec.ts.

test("only the front banner is interactive, and close and swipe advance the stack", async ({ page }) => {
  await page.clock.install();
  await page.goto("/dev/preview/NotificationBanner?chrome=0&variant=stack");
  const region = page.getByRole("region", { name: "Notifications" });
  const banner = region.locator(".notification-banner");
  const peeks = region.locator(".notification-peek");
  const count = region.locator(".notification-count");
  await expect(banner).toBeVisible();
  await page.clock.pauseAt(Date.now() + 1000);
  await expect(region).toHaveAttribute("aria-live", "polite");
  await expect(region.getByRole("button")).toHaveCount(2);
  await expect(peeks).toHaveCount(2);
  await expect(count).toHaveText("3");
  await expect(region.getByRole("button", { name: /Connection request: river_jo/ })).toBeVisible();
  const box = (await banner.boundingBox())!;
  const back = (await peeks.first().boundingBox())!;
  expect(back.y).toBe(box.y);
  expect(back.height - box.height).toBeCloseTo(12);
  expect(back.width).toBeLessThan(box.width);
  expect(box.y).toBeGreaterThanOrEqual(0);
  expect(box.y).toBeLessThan(40);
  expect(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBe(true);

  await region.getByRole("button", { name: "Dismiss notification" }).click();
  await expect(banner).toContainText("mika_42");
  await expect(peeks).toHaveCount(1);
  await expect(count).toHaveText("2");
  const b = (await banner.boundingBox())!;
  await page.mouse.move(b.x + b.width / 2, b.y + b.height / 2);
  await page.mouse.down();
  await page.mouse.move(b.x + b.width / 2, b.y + b.height / 2 - 60, { steps: 4 });
  await page.mouse.up();
  await expect(banner).toContainText("sam accepted your request");
  await expect(peeks).toHaveCount(0);
  await expect(count).toHaveCount(0);
});

test("touch pauses the countdown and only the front banner spends its five seconds", async ({ page }) => {
  await page.clock.install();
  await page.goto("/dev/preview/NotificationBanner?chrome=0&variant=stack");
  const banner = page.locator(".notification-banner");
  await expect(banner).toContainText("river_jo");
  await page.clock.pauseAt(Date.now() + 1000);
  await banner.dispatchEvent("pointerdown", { pointerId: 7, pointerType: "touch", isPrimary: true, button: 0 });
  await page.clock.runFor(8000);
  await expect(banner).toContainText("river_jo");
  await banner.dispatchEvent("pointerup", { pointerId: 7, pointerType: "touch", isPrimary: true, button: 0 });
  await page.clock.runFor(5000);
  await expect(banner).toContainText("mika_42");
  await page.clock.runFor(5000);
  await expect(banner).toContainText("sam accepted your request");
  await page.clock.runFor(5000);
  await expect(banner).toHaveCount(0);
});

test("banners slide in from the top with full motion", { tag: "@motion" }, async ({ page }) => {
  // The 280 ms entrance can be over before the page has loaded, so watch the banner from the
  // moment it is inserted: its vertical offset on every frame until it comes to rest.
  await page.addInitScript(() => {
    const frames: { y: number; running: number }[] = [];
    (window as unknown as { __bannerFrames: typeof frames }).__bannerFrames = frames;
    new MutationObserver((_records, observer) => {
      const banner = document.querySelector<HTMLElement>(".notification-banner");
      if (!banner) return;
      observer.disconnect();
      const start = performance.now();
      const tick = () => {
        frames.push({ y: new DOMMatrixReadOnly(getComputedStyle(banner).transform).m42, running: banner.getAnimations().filter((animation) => animation.playState === "running").length });
        if (performance.now() - start < 600) requestAnimationFrame(tick);
      };
      requestAnimationFrame(tick);
    }).observe(document, { childList: true, subtree: true });
  });
  await page.goto("/dev/preview/NotificationBanner?chrome=0&variant=request");
  await expect(page.locator(".notification-banner")).toHaveCount(1);
  await expect.poll(() => page.evaluate(() => (window as unknown as { __bannerFrames: unknown[] }).__bannerFrames.length), { timeout: 3000 }).toBeGreaterThan(20);
  const frames = await page.evaluate(() => (window as unknown as { __bannerFrames: { y: number; running: number }[] }).__bannerFrames);
  const moving = frames.filter((frame) => frame.running > 0);
  // It starts above its place and moves down over several frames, then rests at 0.
  expect(moving.length, JSON.stringify(frames)).toBeGreaterThan(3);
  expect(Math.min(...moving.map((frame) => frame.y))).toBeLessThan(-10);
  for (let index = 1; index < moving.length; index++) expect(moving[index].y).toBeGreaterThanOrEqual(moving[index - 1].y - 0.5);
  expect(frames.at(-1)).toEqual({ y: 0, running: 0 });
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

test("the profile preview offers Log in as a secondary action", async ({ page }) => {
  await page.goto("/dev/preview/LocalProfileForm?chrome=0");
  const form = page.getByRole("form", { name: "Your profile" });
  const primary = form.getByRole("button", { name: "Continue" });
  const login = form.getByRole("button", { name: "Log in", exact: true });
  await expect(primary).toHaveClass(/primary/);
  await expect(login).toHaveClass(/outline/);
  await expect(login).toHaveAttribute("type", "button");
  await login.focus();
  await page.keyboard.press("Enter");
  await expect(form.getByRole("alert")).toHaveCount(0);
});

test("Terms of Use and Privacy Policy are pages and in the settings menu", async ({ page }) => {
  await page.goto("/legal/terms");
  await expect(page.getByRole("heading", { name: "Terms of Use", level: 1 })).toBeVisible();
  await expect(page.getByText("Version: 2026-12-07-draft")).toBeVisible();
  await page.getByRole("link", { name: "Privacy Policy" }).click();
  await expect(page.getByRole("heading", { name: "Privacy Policy", level: 1 })).toBeVisible();
  await expect(page.getByText("Version: 2026-12-25-draft")).toBeVisible();
  await expect(page.getByText("Brevo can see whether and when an email is opened")).toBeVisible();
  expect(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBe(true);
  await page.goto("/#people");
  await openSettings(page, "Legal");
  await page.getByRole("link", { name: "Privacy Policy" }).click();
  await expect(page.getByRole("dialog", { name: "Privacy Policy" })).toBeVisible();
});
