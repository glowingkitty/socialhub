import { expect, type Locator, type Page } from "@playwright/test";

/**
 * The post box in both designs: the refined one keeps everything behind "Add to your post", has its
 * audience buttons in the row and picks a place with one tap (PostBox.tsx); the earlier one has a
 * "+" that swaps the row, an audience sheet and a place sheet that stays open.
 */
export const isRefined = (page: Page) => page.evaluate(() => document.documentElement.dataset.design === "refined");

export type AudienceChoice = "Everyone" | "Close friends" | "People I've met";
type Tile = "Camera" | "Photo" | "File" | "Project" | "Event" | "Poll" | "Sketch" | "Later" | "Drafts";
const EARLIER: Partial<Record<Tile, string>> = { File: "Add attachment", Photo: "Add attachment", Poll: "Add poll", Project: "Reference a project", Drafts: "Drafts", Later: "Scheduled posts" };

/** Opens something from the box's plus: "Poll", "Later", "Drafts"… */
export async function addToPost(composer: Locator, tile: Tile) {
  if (await isRefined(composer.page())) {
    await composer.getByRole("button", { name: "Add to your post", exact: true }).click();
    await composer.page().getByRole("dialog", { name: "Add to your post" }).getByRole("button", { name: tile, exact: true }).click();
    return;
  }
  await composer.getByRole("button", { name: "Add", exact: true }).click();
  await composer.getByRole("button", { name: EARLIER[tile]!, exact: true }).click();
}

/** The system's file chooser for a post. */
export const openPostAttachmentChooser = (composer: Locator) => addToPost(composer, "File");

export async function openDrafts(composer: Locator) {
  await addToPost(composer, "Drafts");
  const sheet = composer.page().getByRole("dialog", { name: "Drafts" });
  await expect(sheet).toBeVisible();
  return sheet;
}

const SHORT: Record<AudienceChoice, string> = { Everyone: "Everyone", "Close friends": "Close friends", "People I've met": "Met" };

/** Chooses who can see the post, through the row's buttons or the sheet, whichever the box shows. */
export async function chooseAudience(composer: Locator, choice: AudienceChoice) {
  const page = composer.page();
  const button = composer.getByRole("button", { name: SHORT[choice], exact: true });
  if (await isRefined(page)) {
    // Right after opening the page the row may not be drawn yet.
    await expect(button.or(composer.getByRole("button", { name: /^Audience:/ })).filter({ visible: true }).first()).toBeVisible();
    if (await button.isVisible()) await button.click();
    else {
      await composer.getByRole("button", { name: /^Audience:/ }).click();
      await page.getByRole("dialog", { name: "Who can see it?" }).getByRole("button", { name: SHORT[choice], exact: true }).click();
    }
  } else {
    await composer.getByRole("button", { name: /^Audience:/ }).click();
    const sheet = page.getByRole("dialog", { name: "Choose audience" });
    await sheet.getByRole("button", { name: choice.replace("'", "’"), exact: true }).click();
    if (await sheet.isVisible()) await sheet.getByRole("button", { name: "Close", exact: true }).click();
    await expect(sheet).toHaveCount(0);
  }
  await expectAudience(composer, choice);
}

export async function expectAudience(composer: Locator, choice: AudienceChoice, options?: { timeout?: number }) {
  if (await isRefined(composer.page())) {
    // Three buttons, or the single one where the row is too narrow for them.
    await expect(composer.getByRole("button", { name: SHORT[choice], exact: true, pressed: true })
      .or(composer.getByRole("button", { name: `Audience: ${SHORT[choice]}`, exact: true })).filter({ visible: true })).toHaveCount(1, options);
  } else await expect(composer.getByRole("button", { name: `Audience: ${SHORT[choice]}`, exact: true })).toBeVisible(options);
}

/** The place sheet of the box, opened. */
export async function openPlaces(composer: Locator) {
  await composer.getByRole("button", { name: "Add location", exact: true }).click();
  const sheet = composer.page().getByRole("dialog", { name: await isRefined(composer.page()) ? "Add a place" : "Choose location" });
  await expect(sheet).toBeVisible();
  return sheet;
}

/** Picks one place by its name: a venue, "Berlin" for only the city. The sheet is closed afterwards. */
export async function choosePlace(composer: Locator, choice: string | RegExp) {
  const sheet = await openPlaces(composer);
  const row = sheet.getByRole("radio", { name: choice }).or(sheet.getByRole("button", { name: choice }));
  await row.first().click();
  if (!await isRefined(composer.page()) && await sheet.isVisible()) await sheet.getByRole("button", { name: "Done" }).click();
  await expect(sheet).toHaveCount(0);
}

/**
 * Schedules the written post for the suggested time through press and hold on Post, and sends it.
 * Returns the sheet with the scheduled posts, opened.
 */
export async function schedulePost(composer: Locator) {
  const page = composer.page();
  const refined = await isRefined(page);
  await composer.getByRole("button", { name: "Post", exact: true }).hover();
  await page.mouse.down();
  const sheet = page.getByRole("dialog", { name: refined ? "Post later" : "Schedule post", exact: true });
  await expect(sheet).toBeVisible();
  await page.mouse.up();
  if (!refined) {
    await sheet.getByRole("button", { name: "Schedule", exact: true }).click();
    // The sheets close with a notice of when it goes out; the list is under + (owner, build 14).
    await expect(page.getByText(/^Scheduled for /)).toBeVisible();
    const tools = page.getByRole("form", { name: "Create a post" }).getByRole("group", { name: "Post attachments and audience" });
    await tools.locator(".composer-action-toggle").click();
    await tools.getByRole("button", { name: "Scheduled posts" }).click();
    return page.getByRole("dialog", { name: "Scheduled posts" });
  }
  // The time is set first; Post then reads "Schedule" and sends it.
  const sent = page.waitForResponse((response) => new URL(response.url()).pathname.endsWith("/posts") && response.request().method() === "POST");
  await sheet.getByRole("button", { name: "Set time", exact: true }).click();
  await composer.getByRole("button", { name: "Schedule", exact: true }).click();
  await sent;
  await addToPost(composer, "Later");
  return sheet;
}
