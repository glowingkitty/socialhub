import { expect } from "@playwright/test";

export default async function steps(page, { caption, width }) {
  const pause = () => page.waitForTimeout(1150);
  const main = page.locator("#main-content");
  const openGrid = page.locator(".app-shell > .grid-fab");
  const tiles = main.locator(".post-grid-tile");
  const profile = page.getByRole("region", { name: "Profile details" });
  const project = page.getByRole("region", { name: "Project details" });
  const posts = page.getByRole("region", { name: "Post details" });

  await expect(main.locator(".post-entry")).toHaveCount(84);
  caption("The Posts list shows 84 posts visible to this demo account.");
  await pause();
  await openGrid.click();
  await expect(tiles).toHaveCount(48);
  await expect.poll(() => main.locator(".post-grid").first().evaluate((grid) =>
    getComputedStyle(grid).gridTemplateColumns.split(" ").length)).toBe(width < 768 ? 2 : 5);
  await expect(main.locator('[data-post-id="demo-post-soup-tally"] .post-grid-play')).toBeVisible();
  caption("The media grid keeps nearby headings and marks videos with a play badge.");
  await pause();

  await main.locator('[data-post-id="demo-post-balcony-morning"]').click();
  const viewer = page.getByRole("dialog", { name: "Fullscreen post media" });
  await expect(viewer).toBeVisible();
  caption("A tile opens the same fullscreen viewer used in the feed.");
  await pause();
  await viewer.getByRole("button", { name: "View post" }).click();
  await expect(posts.locator(".post-text")).toContainText("balcony seedlings");
  caption("View post slides in the post’s detail page.");
  await pause();
  await posts.getByRole("button", { name: "Back to posts" }).click();
  await expect(posts).toHaveCount(0);

  await page.getByRole("navigation", { name: "Main navigation" }).getByRole("link", { name: "People" }).click();
  await page.getByRole("button", { name: "View Lena's profile" }).click();
  await expect(profile.locator(".post-grid-tile").first()).toBeVisible();
  caption("Lena’s profile opens on a grid of her posts.");
  await profile.locator(".post-grid-tile").first().evaluate((tile) => tile.scrollIntoView({ block: "center" }));
  await pause();
  const postControls = profile.getByRole("group", { name: "Profile post views" });
  await postControls.getByRole("button", { name: "Show list" }).click();
  await expect(profile.locator(".post-entry").first()).toBeVisible();
  caption("The same profile controls switch to the list and map.");
  await pause();
  await postControls.getByRole("button", { name: "Show map" }).click();
  await expect(profile.getByRole("region", { name: "Map of posts" })).toBeVisible();
  await pause();
  await postControls.getByRole("button", { name: "Show list" }).click();

  await profile.getByRole("tab", { name: "Events" }).click();
  await expect(profile.getByRole("region", { name: "Map of events" })).toBeVisible();
  await profile.getByRole("region", { name: "Map of events" }).evaluate((map) => map.scrollIntoView({ block: "center" }));
  caption("The Events tab shows Lena’s events with the mini map and the same controls as Events.");
  await pause();
  const eventControls = profile.getByRole("group", { name: "Profile event views" });
  await eventControls.getByRole("button", { name: "Search and filter" }).click();
  const filters = page.getByRole("dialog", { name: "Filter events" });
  await expect(filters.getByRole("textbox", { name: "Search events" })).toBeVisible();
  await pause();
  await filters.getByRole("button", { name: "Show results" }).click();
  await eventControls.getByRole("button", { name: "Show map" }).click();
  await expect(profile.locator(".section-map-wrap.expanded")).toBeVisible();
  await pause();
  await eventControls.getByRole("button", { name: "Show list" }).click();
  await profile.getByRole("button", { name: "Back to people" }).click();
  await expect(profile).toHaveCount(0);

  await page.getByRole("button", { name: "View Marco's profile" }).click();
  await profile.getByRole("tab", { name: "Projects" }).click();
  await profile.getByRole("button", { name: "View project The repair library" }).click();
  await expect(project.getByRole("heading", { name: "The repair library" })).toBeVisible();
  await expect(page.getByRole("dialog", { name: "The repair library" })).toHaveCount(0);
  caption("The repair library slides in as a project page with members, related posts and events.");
  await pause();
  await project.getByRole("button", { name: "Follow project" }).click();
  await expect(project.getByRole("button", { name: "Following project" })).toHaveAttribute("aria-pressed", "true");
  caption("Following the project updates its action.");
  await pause();
  await project.getByRole("heading", { name: "Related events" }).scrollIntoViewIfNeeded();
  await expect(project.getByRole("heading", { name: "Related events" })).toBeInViewport();
  caption("The project links to its related posts and events.");
  await pause();
}
