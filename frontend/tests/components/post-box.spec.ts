import { expect, test, type Page } from "@playwright/test";
import { openRefined } from "../refined";

// The refined design's post box (docs/ui/refined, boards PhPub, PhPlus, S4*; PostBox.tsx).
const box = (page: Page) => page.getByRole("form", { name: "Create a post" });
const field = (page: Page) => box(page).getByRole("textbox", { name: "Your post" });
const tools = (page: Page) => box(page).locator(".post-box-tools");
const inside = (page: Page) => tools(page).evaluate((row) => row.scrollWidth <= row.clientWidth && [...row.querySelectorAll("button")]
  .filter((button) => button.offsetWidth).every((button) => button.getBoundingClientRect().right <= row.getBoundingClientRect().right + 1));

test("closed: one line of text, five controls and only the icons of the chosen profiles", async ({ page }) => {
  await openRefined(page, "PostComposer", "refinedEmpty");
  await expect(field(page)).toHaveCSS("height", "50px");
  // As on the board: 6 + 50 + 42 + 8, and the plus and microphone in the accent colour.
  expect(Math.round((await box(page).boundingBox())!.height)).toBe(106);
  const accent = await tools(page).getByRole("button", { name: "Everyone" }).evaluate((button) => getComputedStyle(button).backgroundColor);
  await expect(tools(page).getByRole("button", { name: "Record audio clip" })).toHaveCSS("color", accent);
  await expect(box(page).getByRole("switch")).toHaveCount(0);
  await expect(box(page).getByRole("img", { name: /^Also posting via Buffer to Ada on Mastodon/ })).toBeVisible();
  await expect(tools(page).getByRole("button", { name: "Post", exact: true })).toHaveCount(0);
  await field(page).click();
  await expect(box(page).getByRole("switch")).toHaveCount(4);
});

test("a tap turns a profile off for this post and shows its name, which opens the profile", async ({ page }) => {
  await openRefined(page, "PostComposer", "refinedWriting");
  const mastodon = box(page).getByRole("switch", { name: /Ada on Mastodon/ });
  await expect(mastodon).toBeChecked();
  await mastodon.click();
  await expect(mastodon).not.toBeChecked();
  const link = box(page).getByRole("link", { name: "Open @ada@example.social on Mastodon" });
  await expect(link).toHaveAttribute("href", "https://example.social/@ada");
  // Every network shows in the same colour.
  const colours = await box(page).locator("[role=switch][aria-checked=false] .crosspost-platform-icon").evaluateAll((icons) => icons.map((icon) => getComputedStyle(icon).backgroundColor));
  expect(colours.length).toBeGreaterThan(1);
  expect(new Set(colours).size).toBe(1);
});

test("a problem stands at its profile, and Post waits for a text that is too long", async ({ page }) => {
  await openRefined(page, "PostComposer", "refinedTooLong");
  await expect(box(page).getByRole("switch", { name: /Bluesky/ })).toHaveAttribute("data-wrong", "true");
  await expect(box(page).locator("[data-note-for=ch_bluesky]")).toContainText("300");
  await expect(box(page).locator("[data-note-for=ch_instagram]")).toContainText("needs a photo");
  await expect(tools(page).getByRole("button", { name: "Post", exact: true })).toHaveCount(0);
  await box(page).getByRole("switch", { name: /Bluesky/ }).click();
  await expect(tools(page).getByRole("button", { name: "Post", exact: true })).toBeVisible();
});

test("the text shows all of itself, and what is over 2,200 characters is marked", async ({ page }) => {
  await openRefined(page, "PostComposer");
  const whole = () => field(page).evaluate((element) => element.scrollHeight <= element.clientHeight + 1);
  await field(page).fill(Array.from({ length: 30 }, (_, i) => `line ${i}`).join("\n"));
  await expect.poll(async () => (await field(page).boundingBox())!.height).toBeGreaterThan(30 * 20);
  expect(await whole()).toBe(true);
  // Without the cursor the frame gets smaller, the text doesn't: checked once the box has changed.
  await field(page).blur();
  await expect(box(page)).not.toHaveAttribute("data-expanded", /.*/);
  expect(await whole()).toBe(true);
  await field(page).fill("a".repeat(2200) + "bcd");
  await expect(box(page).locator(".over-limit-backdrop mark")).toHaveText("bcd");
  await expect(box(page).getByRole("alert")).toContainText("3 characters over the limit");
});

test("the time chosen in Post later shows as its own line and Post reads Schedule", async ({ page }) => {
  await openRefined(page, "PostComposer", "refinedWriting");
  await box(page).getByRole("button", { name: "Add to your post" }).click();
  await page.getByRole("dialog", { name: "Add to your post" }).getByRole("button", { name: "Later" }).click();
  const sheet = page.getByRole("dialog", { name: "Post later" });
  await sheet.getByRole("button", { name: "Tomorrow" }).click();
  await expect(sheet).toContainText("Tomorrow at 9:00 AM");
  await expect(sheet).toContainText(/Your Buffer accounts \(.*\) are scheduled for the same time/);
  await sheet.getByRole("button", { name: "Pick a time" }).click();
  await expect(sheet.getByLabel("Date")).toBeVisible();
  await sheet.getByRole("button", { name: "Set time" }).click();
  await expect(sheet).toHaveCount(0);
  await expect(box(page).locator("[data-line=time]")).toContainText("Scheduled");
  await expect(tools(page).getByRole("button", { name: "Schedule", exact: true })).toBeVisible();
  await box(page).getByRole("button", { name: "Remove the time" }).click();
  await expect(tools(page).getByRole("button", { name: "Post", exact: true })).toBeVisible();
});

test("one tap picks a place; its × takes it away", async ({ page }) => {
  await openRefined(page, "PostComposer");
  await field(page).fill("Coffee");
  await tools(page).getByRole("button", { name: "Add location" }).click();
  const sheet = page.getByRole("dialog", { name: "Add a place" });
  await sheet.getByRole("button", { name: /The Open Studio/ }).click();
  await expect(sheet).toHaveCount(0);
  await expect(box(page).locator("[data-line=place]")).toContainText("The Open Studio");
  await box(page).getByRole("button", { name: /^Remove location/ }).click();
  await expect(box(page).locator("[data-line=place]")).toHaveCount(0);
});

test("a poll and an event are added from the same sheet", async ({ page }) => {
  await openRefined(page, "PostComposer", "refinedEmpty");
  await tools(page).getByRole("button", { name: "Add to your post" }).click();
  await page.getByRole("button", { name: "Poll", exact: true }).click();
  const poll = page.getByRole("dialog", { name: "Ask something" });
  await expect(poll.getByRole("button", { name: "Add poll" })).toBeDisabled();
  await poll.getByLabel("Question 1").fill("Tea or coffee?");
  await poll.getByLabel("Option 1").fill("Tea");
  await poll.getByLabel("Option 2").fill("Coffee");
  await poll.getByRole("button", { name: "Add poll" }).click();
  await expect(tools(page).getByRole("button", { name: "Post", exact: true })).toBeVisible();
  await tools(page).getByRole("button", { name: "Add to your post" }).click();
  await page.getByRole("button", { name: "Event", exact: true }).click();
  await page.getByRole("dialog", { name: "Event" }).locator(".place-chooser-row").first().click();
  await expect(box(page).locator(".composer-project-row")).toBeVisible();
});

test("Post never leaves the row on small phones; the audience becomes one button there", async ({ page }) => {
  for (const [width, variant, word] of [[390, "refinedWriting", "Post"], [375, "refinedLater", "Schedule"], [320, "refinedLater", "Schedule"], [320, "refinedWriting", "Post"]] as const) {
    await page.setViewportSize({ width, height: 700 });
    await openRefined(page, "PostComposer", variant);
    await field(page).click();
    const post = tools(page).getByRole("button", { name: word, exact: true });
    await expect(post).toBeVisible();
    await expect.poll(() => inside(page)).toBe(true);
    // One row; only the longer "Schedule" may take a second one on the narrowest phone.
    const row = (await tools(page).boundingBox())!;
    expect(row.height).toBeLessThanOrEqual(width === 320 && word === "Schedule" ? 92 : 45);
  }
  await tools(page).getByRole("button", { name: "Audience: Everyone" }).click();
  await page.getByRole("dialog", { name: "Who can see it?" }).getByRole("button", { name: "Close friends" }).click();
  await expect(tools(page).getByRole("button", { name: "Audience: Close friends" })).toBeVisible();
});

test("Met is the bottom bar's filled people icon, and the place button has its filled pin", async ({ page }) => {
  await openRefined(page, "PostComposer", "refinedEmpty");
  // Drawn in the page itself, like the bar (section-glyphs.ts).
  const people = tools(page).getByRole("button", { name: "Met", exact: true }).locator(".icon > svg");
  await expect(people).toBeVisible();
  const drawn = await people.evaluate((svg) => {
    const box = svg.getBoundingClientRect(), shape = (svg as SVGSVGElement).getBBox(), style = getComputedStyle(svg);
    return { width: box.width, height: box.height, shape: Math.min(shape.width, shape.height), fill: style.fill, colour: style.color, opacity: style.opacity };
  });
  expect(drawn).toMatchObject({ width: 20, height: 20, fill: drawn.colour, opacity: "1" });
  expect(drawn.shape).toBeGreaterThan(8);
  await expect(tools(page).getByRole("button", { name: "Add location" }).locator("[data-art=place]")).toBeVisible();
});
