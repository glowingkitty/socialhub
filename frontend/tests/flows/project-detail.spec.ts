import { expect, test } from "@playwright/test";
import { healthy } from "../helpers";

test("opens a project page from a profile and returns through its linked details", async ({ page }) => {
  await page.goto("/#people");
  await page.getByRole("button", { name: "View Marco's profile", exact: true }).click();
  await page.getByRole("tab", { name: "Projects", exact: true }).click();
  const card = page.getByRole("button", { name: "View project The repair library" });
  await card.click();

  const detail = page.getByRole("region", { name: "Project details" });
  const breadcrumb = detail.getByRole("button", { name: "Back to Projects" });
  await expect(detail.getByRole("heading", { name: "The repair library" })).toBeVisible();
  await expect(detail).toBeInViewport();
  await expect(page.getByRole("dialog")).toHaveCount(0);
  await expect(page).toHaveURL(/panel=project%3Arepair-library/);

  await detail.getByRole("button", { name: "Follow project", exact: true }).click();
  await expect(detail.getByRole("button", { name: "Following project" })).toHaveAttribute("aria-pressed", "true");
  await page.reload();
  await expect(detail.getByRole("button", { name: "Following project" })).toBeVisible();
  await detail.getByRole("button", { name: "Following project" }).click();
  await expect(detail.getByRole("button", { name: "Follow project", exact: true })).toHaveAttribute("aria-pressed", "false");

  const relatedEvent = detail.getByRole("button", { name: "View Neurodivergent Crafting Night" });
  await relatedEvent.scrollIntoViewIfNeeded();
  await expect(breadcrumb).toBeInViewport();
  await relatedEvent.click();
  const event = page.getByRole("region", { name: "Event details" });
  await expect(event.getByRole("heading", { name: "Neurodivergent Crafting Night" })).toBeVisible();
  await event.getByRole("button", { name: "Back to Projects", exact: true }).click();
  await expect(detail.getByRole("heading", { name: "The repair library" })).toBeVisible();

  await detail.getByRole("button", { name: /Christopher Sunday repair café update/ }).click();
  const post = page.getByRole("region", { name: "Post details" });
  await expect(post.getByText(/^Sunday repair café update:/)).toBeVisible();
  await post.getByRole("button", { name: "Back to Projects" }).click();

  await detail.getByRole("button", { name: "Explore the project’s community" }).click();
  const space = page.getByRole("region", { name: "Community details" });
  await expect(space.getByRole("heading", { name: "xHain Hack & Makespace", exact: true })).toBeVisible();
  await space.getByRole("button", { name: "Back to Projects", exact: true }).click();
  await breadcrumb.click();
  await expect(card).toBeVisible();
  await expect(page.getByRole("tab", { name: "Projects", exact: true })).toHaveAttribute("aria-selected", "true");
  await healthy(page);
});
