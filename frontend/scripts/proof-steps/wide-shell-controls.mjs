import { expect } from "@playwright/test";

export default async function wideShellControls(page, { device, width, height, caption }) {
  const shell = page.locator(".app-shell");
  const nav = page.getByRole("navigation", { name: "Main navigation" });
  const fallback = page.getByRole("button", { name: "Show controls" });
  const filter = page.getByRole("button", { name: "Search and filter" });
  await expect(filter).toBeVisible();
  await expect(nav).toBeVisible();
  const [tab, button] = await Promise.all([nav.boundingBox(), filter.boundingBox()]);
  const desktop = device === "laptop";
  if (desktop) expect(tab.y + tab.height / 2).toEqual(button.y + button.height / 2);
  else expect(button.y + button.height).toBeLessThan(tab.y);
  caption(desktop ? "The view controls, tabs, and plus button share one row." : "On the phone, the view controls stack above the tabs.");
  await page.waitForTimeout(1000);

  const scroll = async () => {
    if (desktop) {
      await page.mouse.move(width / 2, height / 2);
      await page.mouse.wheel(0, 275);
    } else {
      const cdp = await page.context().newCDPSession(page);
      const point = { x: width / 2, y: height * 0.68 };
      await cdp.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: [point] });
      for (let step = 1; step <= 10; step++) {
        await cdp.send("Input.dispatchTouchEvent", { type: "touchMove", touchPoints: [{ ...point, y: point.y - step * 19 }] });
      }
      await cdp.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
      await cdp.detach();
    }
    await expect(fallback).toBeVisible();
    await expect(shell).toHaveAttribute("data-chrome-hidden", "true");
  };
  caption("Scrolling hides the bars and leaves the Show controls button.");
  await scroll();
  await page.waitForTimeout(850);

  if (desktop) {
    caption("Moving the pointer to the top edge brings the bars back.");
    await page.mouse.move(width / 2, 40, { steps: 8 });
    await expect(nav).toBeVisible();
    await page.waitForTimeout(850);
    caption("The next scroll away from the edge hides the bars again.");
    await scroll();
    await page.waitForTimeout(850);
    caption("Moving to the bottom edge also brings the bars back.");
    await page.mouse.move(width / 2, height - 40, { steps: 8 });
    await expect(nav).toBeVisible();
    await page.waitForTimeout(850);
    await scroll();
    await page.waitForTimeout(650);
    caption("Pressing Tab restores the bars and focuses Settings.");
    await page.keyboard.press("Tab");
    await expect(page.getByRole("button", { name: "Open settings" })).toBeFocused();
  } else {
    caption("Tapping Show controls brings the bars and the full stack back.");
    await fallback.tap();
  }
  await expect(nav).toBeVisible();
  await expect(filter).toBeVisible();
  await page.waitForTimeout(900);
}
