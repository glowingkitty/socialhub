import { expect, test } from "@playwright/test";

const design = () => document.documentElement.dataset.design ?? null;

test("the design switch applies before the app renders and is remembered", async ({ page }) => {
  // Records the attribute at the moment the app first puts something on the page.
  await page.addInitScript(() => {
    new MutationObserver((_, observer) => {
      if (!document.getElementById("root")?.childElementCount) return;
      observer.disconnect();
      (window as { firstFrame?: string | null }).firstFrame = document.documentElement.dataset.design ?? null;
    }).observe(document, { childList: true, subtree: true });
  });
  const first = () => page.evaluate(() => (window as { firstFrame?: string | null }).firstFrame);

  await page.goto("/people");
  await expect(page.locator(".app-shell")).toBeVisible();
  expect(await first()).toBeNull();
  await page.goto("/people?design=refined");
  await expect(page.locator(".app-shell")).toBeVisible();
  expect(await first()).toBe("refined");
  await page.goto("/people");
  await expect(page.locator(".app-shell")).toBeVisible();
  expect(await page.evaluate(design)).toBe("refined");
  await page.goto("/people?design=current");
  await expect(page.locator(".app-shell")).toBeVisible();
  expect(await page.evaluate(design)).toBeNull();
  await page.goto("/people");
  await expect(page.locator(".app-shell")).toBeVisible();
  expect(await page.evaluate(design)).toBeNull();
});
