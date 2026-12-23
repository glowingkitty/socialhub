import { expect, test } from "@playwright/test";

// "Your scheduled post" (owner, 23 Dec 2026): the next scheduled post under the composer, above
// "Your latest post"; Show all (n); a card opens the post with Edit, Change time, Post now and
// Delete. Demo mode (browser-local).
async function schedule(page: import("@playwright/test").Page, text: string) {
  const composer = page.getByRole("form", { name: "Create a post" });
  await composer.getByRole("textbox", { name: "Your post" }).fill(text);
  // Press and hold Post.
  await composer.getByRole("button", { name: "Post", exact: true }).hover();
  await page.mouse.down();
  const editor = page.getByRole("dialog", { name: "Schedule post", exact: true });
  await expect(editor).toBeVisible();
  await page.mouse.up();
  await editor.getByRole("button", { name: "Schedule", exact: true }).click();
  const list = page.getByRole("dialog", { name: "Scheduled posts", exact: true });
  // The composer shows its list after scheduling; close it.
  await expect(list.getByText(text)).toBeVisible();
  await list.getByRole("button", { name: "Close", exact: true }).click();
  await expect(list).toHaveCount(0);
}

test("the next scheduled post shows above the latest one and can be changed, posted or deleted", async ({ page }) => {
  await page.goto("/#posts");
  await schedule(page, "First market morning");
  const section = page.locator("[data-scheduled-own]");
  await expect(section.getByRole("heading", { name: "Your scheduled post" })).toBeVisible();
  await expect(section).toContainText("First market morning");
  await expect(section.locator(".scheduled-own-meta")).toContainText(/at \d/);
  // Above "Your latest post" when there is one.
  const latest = page.locator("[data-latest-own]");
  if (await latest.count()) {
    expect(await section.evaluate((node, other) => !!(node.compareDocumentPosition(other!) & Node.DOCUMENT_POSITION_FOLLOWING), await latest.elementHandle())).toBe(true);
  }
  await expect(section.locator("[data-scheduled-all]")).toHaveCount(0);

  await schedule(page, "Second, a bit later");
  await expect(section.getByRole("button", { name: "Show all (2)" })).toBeVisible();
  await section.getByRole("button", { name: "Show all (2)" }).click();
  await expect(page.locator("[data-scheduled-list] [data-scheduled-post]")).toHaveCount(2);
  await page.locator("[data-scheduled-list] [data-scheduled-post]").first().getByRole("button").click();

  const detail = page.locator("[data-scheduled-detail]");
  await expect(detail.getByRole("button", { name: "Edit", exact: true })).toBeVisible();
  await expect(detail.getByRole("button", { name: "Change time", exact: true })).toBeVisible();
  await expect(detail.getByRole("button", { name: "Post now", exact: true })).toBeVisible();
  await detail.getByRole("button", { name: "Delete", exact: true }).click();
  await detail.getByRole("alert").getByRole("button", { name: "Delete", exact: true }).click();
  await expect(detail).toHaveCount(0);
  await expect(section.locator("[data-scheduled-all]")).toHaveCount(0);
  await expect(section.locator("[data-scheduled-post]")).toHaveCount(1);
});
