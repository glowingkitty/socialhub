import { expect, test } from "@playwright/test";
import { openRefined } from "../refined";

test("who can see it: two people for met, a filled heart for close friends, a globe for everyone", async ({ page }) => {
  for (const [variant, kind, icon] of [["", "met", "users"], ["closeFriends", "close", "heart"], ["public", "public", "globe"]]) {
    await openRefined(page, "PostCard", variant);
    await expect(page.locator(`.post-card [data-audience="${kind}"] [data-lucide="${icon}"]`)).toBeVisible();
  }
});

test("the star stays for close friends without the switch", async ({ page }) => {
  await page.goto("/dev/preview/PostCard?chrome=0&variant=closeFriends&design=current");
  await expect(page.locator('.post-card [data-audience="close"] [data-audience-icon="star"]')).toBeVisible();
  await expect(page.locator(".post-card [data-lucide]")).toHaveCount(0);
});
