import { expect } from "@playwright/test";

export default async function steps(page, { caption, width }) {
  const pause = () => page.waitForTimeout(950);
  const main = page.locator("#main-content");
  const card = main.locator(".post-card").first();
  await expect(card.locator("footer .counts")).toHaveText("0");
  const content = main.locator(".posts-view-content");
  await expect.poll(async () => Math.round((await card.boundingBox()).width - (await content.boundingBox()).width)).toBe(0);
  caption("Posts use the full content width. The footer shows zero comments without a dangling word.");
  await pause();
  const options = page.locator(".app-shell > .options-fab");
  await page.mouse.move(width / 2, 310);
  await page.mouse.wheel(0, 360);
  await expect(options).toHaveAccessibleName("Show controls");
  await expect(options).toBeVisible();
  await expect(page.getByRole("button", { name: "Show grid" })).toHaveCount(0);
  const nav = page.getByRole("navigation", { name: "Main navigation" });
  await expect(nav).toHaveCount(0);
  await expect(page.locator(".app-shell")).toHaveAttribute("data-chrome-hidden", "true");
  caption("Scrolling folds the controls into one up arrow and hides both bars.");
  await pause();
  await options.click();
  const gridButton = page.getByRole("button", { name: "Show grid" });
  await expect(gridButton).toBeVisible();
  await expect(page.getByRole("button", { name: "Show map" })).toBeVisible();
  await expect(page.getByRole("button", { name: "Search and filter" })).toBeVisible();
  await expect(nav).toBeVisible();
  caption("Tapping Show controls restores both bars and all three buttons.");
  await pause();
  await page.mouse.move(width / 2, 310);
  await page.mouse.wheel(0, -180);
  await expect(page.getByRole("button", { name: "Show controls" })).toBeVisible();
  await page.mouse.wheel(0, -75);
  await expect(nav).toHaveCount(0);
  caption("Scrolling up never brings the bars back on its own.");
  await pause();
  await options.click();

  await nav.getByRole("link", { name: "People", exact: true }).click();
  await page.getByRole("button", { name: "View Lena's profile" }).click();
  const profile = page.getByRole("region", { name: "Profile details" });
  const postControls = profile.getByRole("group", { name: "Profile post views" });
  const tiles = profile.locator(".post-grid");
  await expect(tiles).toBeVisible();
  await tiles.evaluate((element) => element.scrollIntoView({ block: "center" }));
  await expect(postControls.getByRole("button", { name: "Show list" })).toBeVisible();
  caption("The profile grid fills its tab, with the same controls floating over the pane.");
  await pause();
  const pane = await profile.boundingBox();
  await page.mouse.move(pane.x + pane.width * 0.52, pane.y + pane.height * 0.48);
  await page.mouse.wheel(0, -300);
  const profileOptions = postControls.getByRole("button", { name: "Show controls" });
  await expect(profileOptions).toBeVisible();
  caption("Scrolling the profile folds its controls independently.");
  await pause();
  await profileOptions.click();
  await expect(postControls.getByRole("button", { name: "Search and filter" })).toBeVisible();
  if (width < 900) {
    await profile.getByRole("button", { name: "Back to people" }).click();
    await nav.getByRole("link", { name: "Events", exact: true }).click();
    await page.getByRole("button", { name: "View Neurodivergent Crafting Night", exact: true }).click();
    const event = page.getByRole("region", { name: "Event details" });
    await expect.poll(async () => Math.abs((await event.boundingBox()).x)).toBeLessThan(1);
    await page.mouse.move(width / 2, 390);
    await page.mouse.wheel(0, 425);
    await expect(event.getByRole("button", { name: "Show controls" })).toBeVisible();
    const breadcrumb = event.getByRole("button", { name: "Events", exact: true });
    await expect.poll(async () => (await breadcrumb.boundingBox()).y).toBeLessThan(35);
    caption("The event breadcrumb stays reachable at the top while the bars are hidden.");
    await pause();
  } else {
    await expect(nav).toBeVisible();
    caption("Desktop split panes keep the shared bars while each stack acts independently.");
  }
}
