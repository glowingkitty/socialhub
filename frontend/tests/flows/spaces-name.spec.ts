import { expect, test } from "../refined";

// The section is called Spaces everywhere; Communities are only the groups inside one space (Marco, 25 Dec 2026).
for (const language of ["en", "de"]) test(`opened from the list, a space leads back to Spaces (${language})`, async ({ page }) => {
  if (language === "de") await page.addInitScript(() => localStorage.setItem("socialhub-language", "de"));
  await page.goto("/#people");
  await page.locator(".nav-position").getByText("Spaces", { exact: true }).click();
  await expect(page).toHaveTitle(/^Spaces · /);
  await expect(page.locator("#main-content h1").filter({ hasText: /./ }).first()).toHaveText("Spaces");
  const card = page.locator("#main-content .item-card, #main-content .gathering").first();
  await card.click();
  const pane = page.locator("#context-pane");
  await expect(pane.locator("h1")).toBeVisible();
  const back = pane.locator("button.back").first();
  await expect(back).toHaveAccessibleName(/Spaces$/);
  if (page.viewportSize()!.width < 900) await expect(back).toHaveText("Spaces");
  await expect(page).toHaveTitle(/^Spaces · /);
  await back.click();
  await expect(page.locator("#context-pane h1")).toHaveCount(0);
});

test("opened from an event, a space leads back to it; an event opened from a person names the person", async ({ page }) => {
  await page.goto("/#people");
  await page.goto("/?panel=event:crafting#events");
  const pane = page.locator("#context-pane");
  await pane.locator(".space-strip-open").click();
  await expect(pane.locator('.opened-item[data-kind="space"] h1')).toBeVisible();
  await expect(pane.locator("button.back").first()).toHaveAccessibleName("Back to Event");
  await page.goto("/?panel=profile:lena&person=lena#people");
  await pane.getByRole("tab", { name: "Events" }).click();
  await pane.locator(".profile-section-pane:not([inert]) .item-card").first().click();
  await expect(pane.locator('.opened-item[data-kind="event"] h1')).toBeVisible();
  await expect(pane.locator("button.back").first()).toHaveAccessibleName("Back to Lena");
});
