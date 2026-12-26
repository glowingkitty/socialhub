import { addToPost, isRefined, openPlaces } from "../post-composer";
import { expect, test, type Locator } from "@playwright/test";
import { HERE, mockPlaces } from "../contact-helpers";

async function checkSheet(sheet: Locator) {
  // As tall as its content: nothing empty above the heading.
  // The refined sheets may open with a picture there, and dim the app behind them instead of blurring it.
  if (await isRefined(sheet.page())) {
    const backdrop = await sheet.evaluate((dialog) => { const { backdropFilter, backgroundColor } = getComputedStyle(dialog, "::backdrop"); return { backdropFilter, backgroundColor }; });
    expect(backdrop.backdropFilter).toBe("none");
    expect(backdrop.backgroundColor).not.toBe("rgba(0, 0, 0, 0)");
  } else {
    expect(await sheet.evaluate((dialog) => dialog.querySelector(".bottom-sheet-header")!.getBoundingClientRect().top - dialog.getBoundingClientRect().top)).toBeLessThan(2);
    expect(await sheet.evaluate((dialog) => getComputedStyle(dialog, "::backdrop").backdropFilter)).toContain("blur(");
  }
  await expect(sheet.getByRole("button", { name: "Close", exact: true })).toBeVisible();
}

test("Location opens the map sheet and Share sends only the selected place", async ({ page, context }) => {
  await context.grantPermissions(["geolocation"]);
  await context.setGeolocation(HERE);
  await mockPlaces(page);
  await page.goto("/#chats");
  await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
  const composer = page.locator(".composer-wrap");
  const field = composer.getByRole("textbox", { name: "Message", exact: true });
  await field.fill("Keep this draft");
  await composer.locator(".composer-action-toggle").click();
  await composer.getByRole("button", { name: "Share a place", exact: true }).click();
  const refined = await isRefined(page);
  const sheet = page.getByRole("dialog", { name: refined ? /^Share a place/ : "Share a place", exact: !refined });
  await checkSheet(sheet);
  await expect(sheet.getByRole("button", { name: "Add", exact: true })).toHaveCount(0);
  // The sheet opens focused on itself, not with a focus ring on the drag handle.
  await expect(sheet).toBeFocused();
  if (refined) {
    await sheet.getByRole("button", { name: /^xHain Hack & Makespace/ }).click();
    await sheet.getByRole("button", { name: "Share", exact: true }).click();
    await expect(sheet).toHaveCount(0);
    await expect(page.getByRole("log", { name: "Messages" }).locator(".chat-place-look").last()).toContainText("xHain Hack & Makespace");
    await expect(field).toHaveValue("Keep this draft");
    return;
  }
  const venue = sheet.getByRole("radio", { name: /xHain Hack & Makespace/ });
  await expect(venue).toBeVisible();
  await venue.click();
  await sheet.getByRole("button", { name: "Share", exact: true }).click();
  await expect(sheet).toHaveCount(0);
  const card = page.getByRole("log", { name: "Messages" }).locator(".chat-place-card").last();
  await expect(card).toContainText("xHain Hack & Makespace");
  await expect(card).toContainText("Grünberger Straße 14");
  await expect(card.getByRole("link").first()).toHaveText("Google Maps");
  await expect(card.getByRole("link").last()).toHaveText(
    await page.evaluate(() => /Mac|iPhone|iPad/.test(navigator.platform + navigator.userAgent)) ? "Apple Maps" : "OpenStreetMap",
  );
  await expect(field).toHaveValue("Keep this draft");
  await expect(page.locator(".conversation-list #chat-excerpt-christopher").first()).toHaveText("xHain Hack & Makespace");
});

test("post secondary actions use one shared sheet at a time", async ({ page }) => {
  await page.goto("/#posts");
  const composer = page.getByRole("form", { name: "Create a post" });
  if (await isRefined(page)) {
    for (const [tile, title] of [["", "Add a place"], ["Poll", "Ask something"], ["Project", "Your projects"], ["Event", "Event"], ["Drafts", "Drafts"], ["Later", "Post later"]] as const) {
      if (tile) await addToPost(composer, tile);
      else await openPlaces(composer);
      const sheet = page.getByRole("dialog", { name: title, exact: true });
      await checkSheet(sheet);
      await expect(page.locator("dialog[open]")).toHaveCount(1);
      await sheet.getByRole("button", { name: "Close", exact: true }).click();
      await expect(sheet).toHaveCount(0);
    }
    await expect(composer.getByRole("button", { name: "Post", exact: true })).toHaveCount(0);
    return;
  }
  for (const [action, title, fromMore] of [
    ["Add location", "Choose location", false],
    [/^Audience:/, "Choose audience", false],
    ["Add poll", "Poll", true],
    ["Reference a project", "Your projects", true],
    ["Drafts", "Drafts", true],
    ["Scheduled posts", "Scheduled posts", true],
  ] as const) {
    if (fromMore) await composer.locator(".composer-action-toggle").click();
    await composer.getByRole("button", { name: action }).click();
    const sheet = page.getByRole("dialog", { name: title, exact: true });
    await checkSheet(sheet);
    await expect(page.locator("dialog[open]")).toHaveCount(1);
    await sheet.getByRole("button", { name: "Close", exact: true }).click();
    await expect(sheet).toHaveCount(0);
  }
  await expect(composer.getByRole("button", { name: "Post", exact: true })).toHaveCount(0);
});
