import { expect, test } from "@playwright/test";
import { preview } from "../helpers";
import { inNewLook } from "../refined";

test("connected profile keeps Message centered between equal Call and Met buttons", async ({ page }) => {
  await preview(page, "ProfileHeader", "connectedActions");
  const refined = await inNewLook(page);
  const row = page.locator(refined ? ".refined-actions .action-row" : ".profile-header .actions");
  const call = row.getByRole("button", { name: "Call", exact: true });
  const message = row.getByRole("button", { name: "Message", exact: true });
  const met = row.getByRole("button", { name: refined ? "Met. Change how you know each other" : "Connection: Met", exact: true });
  await expect(call.locator("svg")).toHaveCount(1);
  // One icon; the only other one on the trigger is the dropdown chevron.
  await expect(met.locator(refined ? ".icon" : "svg:not(.chevron)")).toHaveCount(1);
  await expect.poll(async () => {
    const [left, middle, right, bounds] = await Promise.all([call, message, met, row].map(item => item.boundingBox()));
    return !!(left && middle && right && bounds && left.x < middle.x && middle.x < right.x &&
      Math.abs(left.width - right.width) < 1 && Math.abs(left.height - middle.height) < 1 &&
      Math.abs(right.height - middle.height) < 1 && Math.abs(middle.x + middle.width / 2 - bounds.x - bounds.width / 2) < 1);
  }).toBe(true);
  // Sharing their public profile: beside the picture, or in the sheet of the refined design.
  if (!refined) await expect(page.getByRole("button", { name: /Share Marco/ })).toBeVisible();
  await met.click();
  if (refined) await expect(page.getByRole("dialog").getByRole("button", { name: "Share", exact: true })).toBeVisible();
  await expect(page.getByRole(refined ? "radio" : "menuitemradio", { name: "Met", exact: true })).toBeChecked();
});

test("pushing a People profile removes the People controls and keeps every profile tab reachable", async ({ page }) => {
  await page.goto("/#people");
  const peopleMap = page.locator('.app-shell .map-fab').filter({ visible: true });
  const peopleFilter = page.locator('.app-shell .filter-fab').filter({ visible: true });
  await expect(peopleMap).toBeVisible();
  await expect(peopleFilter).toBeVisible();
  await page.getByRole("button", { name: "View Marco's profile", exact: true }).click();
  const profile = page.locator(".profile-page");
  await expect(profile.getByRole("heading", { name: "Marco", exact: true })).toBeVisible();
  await expect(profile.getByRole("button", { name: "Call", exact: true }).locator("svg")).toHaveCount(1);
  // Beside the list on a laptop the refined design keeps the list's own controls (`MacPersonOpen`).
  const beside = await inNewLook(page) && page.viewportSize()!.width >= 900;
  await expect(peopleMap).toHaveCount(beside ? 1 : 0);
  await expect(peopleFilter).toHaveCount(beside ? 1 : 0);
  const tabs = profile.getByRole("tablist", { name: "Profile sections" });
  await expect(tabs).toBeVisible();
  const overflows = await tabs.getAttribute("data-fit-tabs") === null;
  if (overflows) {
    await expect(tabs).toHaveCSS("mask-image", /linear-gradient/);
    // The refined design keeps the chosen tab in the middle, so it has no start or end to fade.
    if (!await inNewLook(page)) await expect(tabs).toHaveAttribute("data-at-start", "true");
  }
  await tabs.getByRole("tab", { selected: true }).press("End");
  await expect(tabs.getByRole("tab").last()).toHaveAttribute("aria-selected", "true");
  await expect(tabs.getByRole("tab").last()).toBeInViewport();
  if (overflows && !await inNewLook(page)) await expect(tabs).toHaveAttribute("data-at-end", "true");
  await page.getByRole("button", { name: /^Back to people$/i }).click();
  await expect(peopleMap).toBeVisible();
  await expect(peopleFilter).toBeVisible();
});
