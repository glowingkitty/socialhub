import { expect, test } from "@playwright/test";

// Owner bug, 11 Dec 2026: a clock button sat after "…". The toolbar is camera, location,
// audience and "…", then Post; scheduling is press-and-hold on Post and the scheduled list is
// in "…".
for (const viewport of [{ width: 390, height: 844 }, { width: 1440, height: 900 }]) {
  test(`post toolbar has no schedule button (${viewport.width}px)`, async ({ page }) => {
    await page.setViewportSize(viewport);
    await page.goto("/#posts");
    const tools = page.locator("[data-post-composer]").getByRole("group", { name: "Post attachments and audience" });
    await expect(tools).toBeVisible();
    await expect(tools.getByRole("button", { name: "Scheduled posts" })).toHaveCount(0);
    await expect(tools.locator(".composer-schedule-clock")).toHaveCount(0);
    const names = await tools.getByRole("button").evaluateAll((buttons) =>
      buttons.filter((b) => (b as HTMLElement).offsetParent !== null)
        .map((b) => b.getAttribute("aria-label") ?? b.textContent?.trim() ?? ""));
    expect(names).toHaveLength(5);
    expect(names[0]).toBe("Take a photo or video");
    expect(names[1]).toBe("Add location");
    expect(names[3]).toBe("More");
    expect(names[4]).toBe("Post");

    await tools.getByRole("button", { name: "More", exact: true }).click();
    await page.getByRole("menuitem", { name: "Scheduled posts" }).click();
    await expect(page.getByRole("dialog", { name: "Scheduled posts" })).toBeVisible();
  });
}
