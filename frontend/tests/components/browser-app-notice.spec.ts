import { expect, test } from "@playwright/test";

test("install and update actions fit the bare preview and support keyboard focus", async ({ page }) => {
  for (const [variant, action] of [["install", "Install"], ["default", "Reload"]]) {
    const query = variant === "default" ? "" : `&variant=${variant}`;
    await page.goto(`/dev/preview/BrowserAppNotice?chrome=0${query}`);
    const notice = page.getByRole("region", { name: variant === "install" ? "Install SocialHub" : "SocialHub update" });
    await expect(notice.getByRole("status")).toBeVisible();
    const later = notice.getByRole("button", { name: "Later" });
    await later.focus();
    await expect(later).toBeFocused();
    await page.keyboard.press("Tab");
    await expect(notice.getByRole("button", { name: action })).toBeFocused();
    expect(await notice.evaluate((element) => element.scrollWidth <= element.clientWidth)).toBe(true);
    expect(await page.locator("body").evaluate((element) => element.scrollWidth <= innerWidth)).toBe(true);
  }
});
