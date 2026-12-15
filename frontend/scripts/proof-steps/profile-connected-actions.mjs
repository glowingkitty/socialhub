import { expect } from "@playwright/test";

export default async function (page, { checkpoint, caption }) {
  await page.getByRole("button", { name: "View Marco's profile", exact: true }).click();
  const profile = page.locator(".profile-page");
  await expect(profile.getByRole("button", { name: "Call", exact: true }).locator(".call-icon")).toBeVisible();
  await expect(page.locator(".app-shell > button.map-fab")).toHaveCount(0);
  await expect(profile.locator(".inline-profile-controls").first().getByRole("button").first()).toHaveCSS("position", "relative");
  caption("Call and the relationship menu flank Message, and post controls sit below the tabs.");
  await checkpoint("connected-profile");

  await profile.getByRole("button", { name: /^Connection:/ }).click();
  const met = page.getByRole("menuitemradio", { name: "Met", exact: true });
  await expect(met).toBeVisible();
  await met.click();
  await expect(profile.getByRole("button", { name: "Connection: Met", exact: true })).toBeVisible();
  caption("Met shows the relationship icon once, and the menu still changes the relationship.");
  await checkpoint("met-profile");

  const tabs = profile.getByRole("tablist", { name: "Profile sections" });
  await tabs.getByRole("tab", { selected: true }).press("End");
  await expect(tabs.getByRole("tab").last()).toHaveAttribute("aria-selected", "true");
  await expect(tabs.getByRole("tab").last()).toBeInViewport();
  caption("The section strip keeps the last tab reachable.");
  await checkpoint("last-section");
}
