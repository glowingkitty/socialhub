import { expect } from "@playwright/test";

export default async function cornerHover(page, { width, height, caption }) {
  const shell = page.locator(".app-shell");
  const nav = page.getByRole("navigation", { name: "Main navigation" });
  const grid = shell.locator(":scope > .grid-fab");
  const plus = shell.locator(":scope > .add-fab");
  const menu = page.getByRole("button", { name: "Open settings" });
  const fade = page.locator('[data-scroll-owner="main-content"][data-scroll-edge="bottom"]');
  await expect(grid).toBeVisible();
  caption("The controls sit at the outer corners, level with the centered tabs.");
  await page.waitForTimeout(850);

  const scroll = async (delta) => {
    await page.mouse.move(width / 2, height / 2);
    await page.mouse.wheel(0, delta);
    await expect(shell).toHaveAttribute("data-chrome-hidden", "true");
    await expect(nav).toHaveCount(0);
  };
  caption("Scrolling hides both bars and leaves the fallback at the lower-left corner.");
  await scroll(285);
  await page.waitForTimeout(900);

  caption("Moving to the top reveals the bars. The post remains visible through the tint.");
  await page.mouse.move(width / 2, 24, { steps: 8 });
  await expect(menu).toBeVisible();
  await expect(nav).toBeVisible();
  await page.waitForTimeout(900);

  caption("Scrolling away from the edge hides the bars again.");
  await scroll(180);
  await page.waitForTimeout(800);

  caption("The bottom edge restores the tab bar and corner buttons over a soft, localized tint.");
  await page.mouse.move(width / 2, height - 16, { steps: 8 });
  await expect(fade).toHaveCSS("opacity", "1");
  await expect(fade).toHaveCSS("background-color", "rgba(0, 0, 0, 0)");
  await expect(fade).toHaveCSS("background-image", /0\.1\).*0\) 100%/);
  await expect(fade).toHaveCSS("mask-image", /linear-gradient/);
  await expect(fade).toHaveCSS("pointer-events", "none");
  await expect.poll(async () => {
    const [left, right, tab] = await Promise.all([grid, plus, nav].map(locator => locator.boundingBox()));
    const center = (rect) => rect.y + rect.height / 2;
    if (!left || !right || !tab) return Infinity;
    return Math.max(Math.abs(left.x - 24), Math.abs(width - 24 - right.x - right.width),
      Math.abs(center(left) - center(tab)), Math.abs(center(right) - center(tab)));
  }).toBeLessThan(1);
  await page.waitForTimeout(1300);
}
