import { expect, test } from "@playwright/test";
import { preview } from "../helpers";

test("connected profile keeps Message centered between equal Call and Met buttons", async ({ page }) => {
  await preview(page, "ProfileHeader", "connectedActions");
  const row = page.locator(".profile-header .actions");
  const call = row.getByRole("button", { name: "Call", exact: true });
  const message = row.getByRole("button", { name: "Message", exact: true });
  const met = row.getByRole("button", { name: "Connection: Met", exact: true });
  await expect(call.locator(".call-icon")).toHaveCount(1);
  // The only other SVG on the trigger is the dropdown chevron.
  await expect(met.locator("svg:not(.chevron)")).toHaveCount(1);
  await expect.poll(async () => {
    const [left, middle, right, bounds] = await Promise.all([call, message, met, row].map(item => item.boundingBox()));
    return !!(left && middle && right && bounds && left.x < middle.x && middle.x < right.x &&
      Math.abs(left.width - right.width) < 1 && Math.abs(left.height - middle.height) < 1 &&
      Math.abs(right.height - middle.height) < 1 && Math.abs(middle.x + middle.width / 2 - bounds.x - bounds.width / 2) < 1);
  }).toBe(true);
  await expect(page.getByRole("button", { name: /Share Marco/ })).toBeVisible();
  await met.click();
  await expect(page.getByRole("menuitemradio", { name: "Met", exact: true })).toBeChecked();
});

test("pushing a People profile removes the People controls and keeps every profile tab reachable", async ({ page }) => {
  await page.goto("/#people");
  const peopleMap = page.locator('.app-shell > button.map-fab');
  const peopleFilter = page.locator('.app-shell > button.filter-fab');
  await expect(peopleMap).toBeVisible();
  await expect(peopleFilter).toBeVisible();
  await page.getByRole("button", { name: "View Marco's profile", exact: true }).click();
  const profile = page.locator(".profile-page");
  await expect(profile.getByRole("heading", { name: "Marco", exact: true })).toBeVisible();
  await expect(profile.getByRole("button", { name: "Call", exact: true }).locator(".call-icon")).toHaveCount(1);
  await expect(peopleMap).toHaveCount(0);
  await expect(peopleFilter).toHaveCount(0);
  const postControls = profile.locator(".inline-profile-controls").first();
  await expect(postControls.getByRole("button").first()).toHaveCSS("position", "relative");
  const tabs = profile.getByRole("tablist", { name: "Profile sections" });
  await expect(tabs).toBeVisible();
  const overflows = await tabs.getAttribute("data-fit-tabs") === null;
  if (overflows) {
    await expect(tabs).toHaveCSS("mask-image", /linear-gradient/);
    await expect(tabs).toHaveAttribute("data-at-start", "true");
  }
  await tabs.getByRole("tab", { selected: true }).press("End");
  await expect(tabs.getByRole("tab").last()).toHaveAttribute("aria-selected", "true");
  await expect(tabs.getByRole("tab").last()).toBeInViewport();
  if (overflows) await expect(tabs).toHaveAttribute("data-at-end", "true");
  await page.getByRole("button", { name: /^Back to people$/i }).click();
  await expect(peopleMap).toBeVisible();
  await expect(peopleFilter).toBeVisible();
});
