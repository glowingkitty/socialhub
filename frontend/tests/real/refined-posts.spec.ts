import { expect, test, type Page } from "@playwright/test";
import { API_URL } from "../../playwright.real.config";
import { openLatestOwnPost } from "../latest-own-post";
import { chooseAudience } from "../post-composer";
import { account, entitle, opened, signUp } from "./backend";

// The refined Posts with a real account (docs/ui/refined, `R2PostsB`, `PhComments`): what the demo can't show.
test("a real account can post to everyone from the box, and its comments carry their time", async ({ page }, info) => {
  test.setTimeout(180_000);
  await page.setViewportSize({ width: 390, height: 844 });
  await signUp(page, account("refinedposts"));
  await page.goto("/posts?design=refined&theme=dark");
  const box = page.getByRole("form", { name: "Create a post" });
  const audience = box.getByRole("group", { name: "Audience", exact: true });
  await expect(audience.getByRole("button")).toHaveCount(3);
  const everyone = audience.getByRole("button", { name: "Everyone", exact: true });
  await expect(everyone).toBeVisible();
  await page.screenshot({ path: info.outputPath("box-closed.png") });
  await everyone.click();
  await expect(everyone).toHaveAttribute("aria-pressed", "true");
  await page.screenshot({ path: info.outputPath("box-everyone.png") });

  await audience.getByRole("button").nth(1).click();
  await box.getByRole("textbox", { name: "Your post" }).fill("Tea at the workshop on Saturday.");
  await box.getByRole("button", { name: "Post", exact: true }).click();
  // The own post stands in the "Your latest post" row and opens from there.
  await expect(page.locator("#main-content .latest-own-row")).toContainText("Tea at the workshop on Saturday.", { timeout: 30_000 });
  const card = await openLatestOwnPost(page);
  // The own post opens with its comments already showing.
  await expect(card.locator('[data-post-action="comments"]')).toHaveAttribute("aria-expanded", "true");
  await page.getByRole("textbox", { name: "Add a comment" }).fill("I bring the cups.");
  const sent = page.waitForResponse((r) => r.url() === API_URL + "/posts" && r.request().method() === "POST");
  await page.getByRole("button", { name: "Post comment" }).click();
  expect((await sent).ok()).toBeTruthy();
  await expect(page.locator(".comment", { hasText: "I bring the cups." }).locator("time")).toBeVisible({ timeout: 30_000 });
  await page.screenshot({ path: info.outputPath("comments.png") });
});

test("two accounts comment on a public post: right names and times, after a reload too, and deleting works", async ({ page, browser }, info) => {
  test.setTimeout(240_000);
  const author = account("commenthost");
  const reader = account("commentguest");
  const other = await browser.newContext({ viewport: { width: 390, height: 844 } });
  try {
    const guest = await other.newPage();
    await page.setViewportSize({ width: 390, height: 844 });
    await signUp(page, author);
    await signUp(guest, reader);
    await entitle(author);
    await entitle(reader);
    await page.goto("/posts?design=refined");
    await opened(page);
    const box = page.getByRole("form", { name: "Create a post" });
    await box.getByRole("textbox", { name: "Your post" }).fill("Soup night at the workshop.");
    await chooseAudience(box, "Everyone");
    await box.getByRole("button", { name: "Post", exact: true }).click();
    const row = page.locator("#main-content .latest-own-row");
    await expect(row).toContainText("Soup night at the workshop.", { timeout: 45_000 });
    const card = await openLatestOwnPost(page);
    await card.locator('[data-post-action="share"]').click();
    const shared = await page.getByRole("textbox", { name: "Post link" }).inputValue();
    const link = new URL(`//${shared.replace(/^https?:\/\//, "")}`, page.url()).href;

    const write = async (on: Page, text: string) => {
      const started = Date.now();
      await on.getByRole("textbox", { name: "Add a comment" }).fill(text);
      const sent = on.waitForResponse((r) => r.url() === API_URL + "/posts" && r.request().method() === "POST");
      await on.getByRole("button", { name: "Post comment" }).click();
      const answer = await sent;
      expect(answer.ok()).toBeTruthy();
      expect((await answer.json()).status).toBe("published");
      return started;
    };
    const comment = (on: Page, text: string) => on.locator(".comment", { hasText: text });
    /** The name beside the comment, and its time within a minute of when it was written. */
    const check = async (on: Page, text: string, name: string, started: number) => {
      const entry = comment(on, text);
      await expect(entry.locator("strong")).toContainText(name, { timeout: 30_000 });
      const time = entry.locator("time");
      await expect(time).toBeVisible();
      await expect(time).not.toHaveText("");
      expect(Math.abs(Date.parse((await time.getAttribute("datetime"))!) - started)).toBeLessThan(60_000);
    };
    const openComments = async (on: Page) => {
      // Right after loading, the app shows the signed-out view until the account is open.
      await expect(on.locator(".app-shell:not(.guest-shell)")).toHaveCount(1, { timeout: 30_000 });
      if (!(await on.getByRole("textbox", { name: "Add a comment" }).isVisible())) await on.locator('[data-post-action="comments"]').last().click();
      await expect(on.getByRole("textbox", { name: "Add a comment" })).toBeVisible();
    };

    // The reader opens the post by its link and comments; it stays after a reload.
    await guest.goto(link);
    const details = guest.getByRole("region", { name: "Post details" });
    await expect(details).toContainText("Soup night at the workshop.", { timeout: 30_000 });
    await openComments(guest);
    const guestAt = await write(guest, "I bring the bread.");
    await guest.reload();
    await expect(details).toContainText("Soup night at the workshop.", { timeout: 30_000 });
    await openComments(guest);
    await check(guest, "I bring the bread.", "", guestAt);

    // The author reads it under the reader's name and answers; the reader reads the answer under the author's.
    await page.goto(link);
    await expect(page.getByRole("region", { name: "Post details" })).toBeVisible({ timeout: 30_000 });
    await openComments(page);
    await check(page, "I bring the bread.", reader.username, guestAt);
    const authorAt = await write(page, "Then I make the soup.");
    await page.screenshot({ path: info.outputPath("comments-author.png") });
    await guest.reload();
    await openComments(guest);
    await check(guest, "Then I make the soup.", author.username, authorAt);
    await guest.screenshot({ path: info.outputPath("comments-reader.png") });

    // The reader's own comment can be deleted, someone else's can't; it is gone for both.
    await expect(comment(guest, "I bring the bread.")).toHaveCount(1);
    await comment(guest, "Then I make the soup.").getByRole("button").click();
    await expect(guest.getByRole("menuitem", { name: "Report comment" })).toBeVisible();
    await expect(guest.getByRole("menuitem", { name: "Delete comment" })).toHaveCount(0);
    await guest.keyboard.press("Escape");
    await comment(guest, "I bring the bread.").getByRole("button").click();
    await guest.getByRole("menuitem", { name: "Delete comment" }).click();
    await guest.getByRole("dialog", { name: "Delete comment" }).getByRole("button", { name: "Delete comment" }).click();
    await expect(comment(guest, "I bring the bread.")).toHaveCount(0);
    for (const on of [guest, page]) {
      await on.reload();
      await openComments(on);
      await expect(comment(on, "Then I make the soup.")).toBeVisible({ timeout: 30_000 });
      await expect(comment(on, "I bring the bread.")).toHaveCount(0);
    }
  } finally {
    await other.close();
  }
});
