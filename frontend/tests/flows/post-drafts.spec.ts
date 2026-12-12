import { expect, test, type Page } from "@playwright/test";

// Several drafts (docs/specs/posting.md "Drafts"): the demo keeps them in this browser, with the
// same list, "New draft", open and delete as an account's synced drafts.
const composer = (page: Page) => page.locator("[data-post-composer]");
const field = (page: Page) => composer(page).getByRole("textbox", { name: "Your post" });

/** The text of this browser's copy of the open draft (restored after a reload). */
const openCopy = (page: Page) => page.evaluate(() => new Promise<string>((resolve) => {
  const request = indexedDB.open("socialhub-post-draft", 1);
  request.onerror = () => resolve("");
  request.onsuccess = () => {
    const db = request.result;
    if (!db.objectStoreNames.contains("drafts")) { db.close(); resolve(""); return; }
    const all = db.transaction("drafts").objectStore("drafts").getAll();
    all.onsuccess = () => { db.close(); resolve((all.result as { text?: string }[]).map(({ text }) => text ?? "").join("|")); };
    all.onerror = () => { db.close(); resolve(""); };
  };
}));

async function drafts(page: Page) {
  await composer(page).getByRole("button", { name: "More", exact: true }).click();
  await page.getByRole("menuitem", { name: "Drafts", exact: true }).click();
  const sheet = page.getByRole("dialog", { name: "Drafts" });
  await expect(sheet.getByText("Kept in this browser only.")).toBeVisible();
  return sheet;
}

test("the demo keeps several drafts: start another, switch back, delete, and a reload keeps them", async ({ page }) => {
  await page.goto("/#posts");
  await field(page).fill("First idea for the weekend");
  // Saved a moment after typing stops.
  await expect(async () => {
    const sheet = await drafts(page);
    try {
      await expect(sheet.locator("li").filter({ hasText: "First idea for the weekend" })).toHaveCount(1, { timeout: 1000 });
    } finally {
      await sheet.getByRole("button", { name: "Close", exact: true }).click();
    }
  }).toPass({ timeout: 15_000 });

  let sheet = await drafts(page);
  await sheet.getByRole("button", { name: "New draft", exact: true }).click();
  await expect(sheet).toHaveCount(0);
  await expect(field(page)).toHaveValue("");
  await field(page).fill("Second idea");
  await expect(async () => {
    const list = await drafts(page);
    try {
      await expect(list.locator("li")).toHaveCount(2, { timeout: 1000 });
    } finally {
      await list.getByRole("button", { name: "Close", exact: true }).click();
    }
  }).toPass({ timeout: 15_000 });

  sheet = await drafts(page);
  const second = sheet.locator("li").filter({ hasText: "Second idea" });
  await expect(second).toContainText("Open now");
  await sheet.locator("li").filter({ hasText: "First idea for the weekend" }).getByRole("button", { name: "Open", exact: true }).click();
  await expect(field(page)).toHaveValue("First idea for the weekend");

  // This browser's copy of the open draft follows a moment after the change.
  await expect.poll(() => openCopy(page)).toBe("First idea for the weekend");
  await page.reload();
  await expect(field(page)).toHaveValue("First idea for the weekend");
  sheet = await drafts(page);
  await expect(sheet.locator("li")).toHaveCount(2);
  await sheet.locator("li").filter({ hasText: "Second idea" }).getByRole("button", { name: "Delete", exact: true }).click();
  await sheet.getByRole("button", { name: "Delete draft", exact: true }).click();
  await expect(sheet.locator("li")).toHaveCount(1);
  await expect(field(page)).toHaveValue("First idea for the weekend");
});
