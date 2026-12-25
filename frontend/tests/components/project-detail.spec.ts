import { expect, test } from "@playwright/test";
import { events, healthy, listen, preview } from "../helpers";
import { inNewLook } from "../refined";

test("project preview exposes related content and supports keyboard navigation", async ({ page }) => {
  await preview(page, "ProjectDetail");
  await expect(page.getByRole("heading", { name: "The repair library" })).toBeVisible();
  const refined = await inNewLook(page);
  if (refined) await expect(page.getByRole("tab")).toHaveText(["Posts", "About", "Events"]);
  else for (const name of ["People making together", "Related posts", "Related events"])
    await expect(page.getByRole("heading", { name })).toBeVisible();
  await expect(page.locator(".project-detail")).toHaveCSS("min-width", "0px");

  if (refined) {
    // The sections by keyboard; Follow is left out of the refined design for now.
    await page.getByRole("tab", { name: "Posts" }).focus();
    await page.keyboard.press("End");
    await expect(page.getByRole("tab", { name: "Events" })).toHaveAttribute("aria-selected", "true");
  } else {
    const follow = page.getByRole("button", { name: "Follow project", exact: true });
    await follow.focus();
    await page.keyboard.press("Enter");
    await expect(page.getByRole("button", { name: "Following project" })).toHaveAttribute("aria-pressed", "true");
  }
  await listen(page);
  await page.getByRole("button", { name: "View Neurodivergent Crafting Night" }).click();
  await expect.poll(() => events(page)).toEqual(["event:crafting"]);
  await healthy(page);
});

test("missing project preview has a back control and an empty state", async ({ page }) => {
  await preview(page, "ProjectDetail", "missing");
  await expect(page.getByText("This project isn’t available. It may have been deleted, or it isn’t shared with you.")).toBeVisible();
  await listen(page);
  await page.getByRole("button", { name: "Back to Projects" }).click();
  await expect.poll(() => events(page)).toEqual(["back"]);
});
