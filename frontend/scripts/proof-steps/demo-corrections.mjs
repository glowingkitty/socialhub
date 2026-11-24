import { expect } from "@playwright/test";

export default async function demoCorrections(page, { device, width, height, caption }) {
  const desktop = device === "laptop";
  const shell = page.locator(".app-shell");
  const main = page.locator("#main-content");
  const grid = shell.locator(".grid-fab");
  const map = shell.locator(".map-fab");
  const filter = shell.locator(".filter-fab");
  const nav = page.getByRole("navigation", { name: "Main navigation" });
  const plus = shell.locator(".add-fab");
  const search = page.getByRole("textbox", { name: "Search posts" });

  await expect(main.locator(".post-card").first()).toBeVisible();
  caption("The first control switches between list and grid. The second always opens or closes the map.");
  await grid.click();
  await expect(main.locator(".post-grid-tile").first()).toBeVisible();
  await page.waitForTimeout(650);
  await map.click();
  await expect(map).toHaveAttribute("aria-pressed", "true");
  await expect(grid).toHaveAccessibleName("Show list");
  await expect(main.getByRole("region", { name: "Map of posts" })).toBeVisible();
  await page.waitForTimeout(950);
  await grid.click();
  await expect(map).toHaveAttribute("aria-pressed", "false");
  await expect(main.locator(".post-card").first()).toBeVisible();

  caption(desktop ? "Ctrl+F focuses the app search. The query ignores accents and case." : "Search and filter finds the post even with different accents and letter case.");
  if (desktop) await page.keyboard.press("Control+f");
  else await filter.tap();
  await expect(search).toBeFocused();
  await search.fill("BÁLCONY");
  if (!desktop) await page.getByRole("button", { name: "Show results" }).tap();
  const mark = main.locator(".post-text mark");
  await expect(mark).toHaveText("balcony");
  await page.waitForTimeout(1750);
  const photo = main.locator('[data-post-id="demo-post-balcony-morning"] .media-button');
  await photo.click();
  const viewer = page.getByRole("dialog", { name: "Fullscreen post media" });
  caption("The viewer keeps the caption highlight and focuses the media without a border.");
  await expect(viewer.locator(".viewer-caption-preview mark")).toHaveText("balcony");
  await expect(viewer.locator(".stage")).toBeFocused();
  await expect(viewer.locator(".stage")).toHaveCSS("outline-style", "none");
  await page.waitForTimeout(1600);
  await viewer.getByRole("button", { name: "Close fullscreen media" }).click();
  await expect(viewer).toHaveCount(0);
  if (desktop) await page.keyboard.press("Escape");
  else {
    await filter.tap();
    await page.getByRole("button", { name: "Reset filters" }).tap();
    await page.getByRole("button", { name: "Show results" }).tap();
  }
  await expect(main.locator("mark")).toHaveCount(0);

  if (desktop) {
    await page.mouse.click(12, height / 2);
    await page.mouse.move(width / 2, height / 2);
    await page.mouse.wheel(0, 300);
    await expect(shell).toHaveAttribute("data-chrome-hidden", "true");
    caption("Hovering at the bottom reveals the tabs and the corner controls over a soft fade.");
    await page.mouse.move(width / 2, height - 12, { steps: 7 });
    await expect(shell).not.toHaveAttribute("data-chrome-hidden", "true");
    await expect(nav).toBeVisible();
    await expect.poll(async () => {
      const [tab, left, right, content] = await Promise.all([nav, grid, plus, main.locator(".posts-view-content")].map((element) => element.boundingBox()));
      if (!tab || !left || !right || !content) return Infinity;
      return Math.max(
        Math.abs(tab.y + tab.height / 2 - (left.y + left.height / 2)),
        Math.abs(left.x - content.x),
        Math.abs(right.x + right.width - (content.x + content.width)),
      );
    }).toBeLessThanOrEqual(1);
    const fade = page.locator('[data-scroll-owner="main-content"][data-scroll-edge="bottom"]');
    await expect(fade).toHaveCSS("opacity", "1");
    await expect(fade).toHaveCSS("pointer-events", "none");
    await expect(fade).toHaveCSS("background-image", /0\.16\).*0\) 100%/);
  } else {
    caption("The phone keeps the view controls stacked above the tabs.");
    await expect(nav).toBeVisible();
    await expect(grid).toBeVisible();
  }
  await page.waitForTimeout(1350);
}
