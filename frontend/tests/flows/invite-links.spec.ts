import { expect, test, type Page } from "@playwright/test";
import { healthy } from "../helpers";
import { closeSettings, openSettings } from "../settings";
import { inNewLook } from "../refined";

// Share screen, profile link and connection requests in the fixtures demo
// (docs/specs/invite-links.md, docs/specs/profile-links.md). The live flows are in
// tests/real/profile-links.spec.ts and tests/real/invite-links.spec.ts.

async function openShare(page: Page) {
  await page.getByRole("button", { name: "Share your profile" }).first().click();
  const share = page.getByRole("region", { name: "Share profile" });
  await expect(share.locator(".qr")).toBeVisible();
  return share;
}

for (const [width, height] of [[390, 664], [320, 568], [390, 844], [768, 1024], [1440, 900]]) {
  test(`share fits ${width}×${height} without scrolling and shows no username`, async ({ page }, info) => {
    test.skip(info.project.name !== "phone");
    await page.setViewportSize({ width, height });
    await page.goto("/people");
    const share = await openShare(page);
    // Nothing below the fold: the column and every control end inside the screen.
    const screen = (await share.boundingBox())!;
    // The earlier design's round button for waiting people is cut by the screen's edge on purpose.
    const parts = await share.locator("h1, .qr, .portrait-wrap, button:not(.pending-circle-button)").filter({ visible: true }).all();
    expect(parts.length).toBeGreaterThan(5);
    await expect(share.getByRole("button", { name: /^Share (profile )?link$/ })).toBeVisible();
    for (const locator of parts) {
      const box = (await locator.boundingBox())!;
      expect(box.y + box.height, await locator.evaluate((node) => node.className)).toBeLessThanOrEqual(screen.y + screen.height - 4);
      expect(box.height).toBeGreaterThan(10);
    }
    // The share pane itself sits inside the viewport (the People page behind it scrolls on its own).
    expect(screen.y).toBeGreaterThanOrEqual(0);
    expect(screen.y + screen.height).toBeLessThanOrEqual(height + 1);
    expect(await share.evaluate((node) => getComputedStyle(node).overflowY === "hidden" || node.scrollHeight <= node.clientHeight)).toBe(true);
    // The private name, never "socialhub / @username".
    await expect(share.getByText(/socialhub \/|@/)).toHaveCount(0);
    await expect(share.locator("h1")).not.toHaveText("");
    await healthy(page);
  });
}

test("the profile link is copied, stays the same, and Reset in Settings replaces it", async ({ page, context }, info) => {
  test.skip(info.project.name !== "phone");
  await context.grantPermissions(["clipboard-read", "clipboard-write"]);
  await page.goto("/people");
  const share = await openShare(page);
  const pill = share.getByRole("button", { name: /^Share (profile )?link$/ });
  await pill.click();
  await expect(share.getByRole("status")).toContainText("Profile link copied");
  const first = await page.evaluate(() => navigator.clipboard.readText());
  // The public profile link with the secret code in the fragment (never sent to a server).
  expect(first).toMatch(/^https:\/\/socialhub\.example\/u\/~me#c=[A-Za-z0-9_-]{43}$/);
  // The refined page has the one button; a second tap gives the same link again.
  await page.evaluate(() => navigator.clipboard.writeText(""));
  await share.getByRole("button", { name: "Copy profile link" }).or(pill).last().click();
  await expect.poll(() => page.evaluate(() => navigator.clipboard.readText())).not.toBe("");
  expect(await page.evaluate(() => navigator.clipboard.readText())).toBe(first);
  await share.getByRole("button", { name: "Close share profile" }).click();

  // Reset lives in Settings → Privacy and security.
  const menu = await openSettings(page, "Privacy and security");
  // The refined page has one row per action.
  const refined = await inNewLook(page);
  const group = refined ? menu.getByRole("group", { name: "Privacy", exact: true }) : menu.getByRole("group", { name: "Your profile link" });
  await group.getByRole("button", { name: refined ? "Reset profile link" : "Reset link" }).click();
  const dialog = page.getByRole("dialog", { name: "Reset your profile link?" });
  await expect(dialog).toContainText("stop working right away");
  await dialog.getByRole("button", { name: "Reset link" }).click();
  await expect(group.getByRole("status").filter({ hasText: "Profile link reset" })).toHaveText("Profile link reset. Links you shared before no longer work.");
  await group.getByRole("button", { name: refined ? "Copy profile link" : "Copy link" }).click();
  const second = await page.evaluate(() => navigator.clipboard.readText());
  expect(second).not.toBe(first);
  expect(second).toMatch(/\/u\/~me#c=/);
});

test("requests: accept opens where you met, reject is undone in Settings, the circle follows the count", async ({ page }, info) => {
  test.skip(info.project.name !== "phone");
  await page.goto("/people");
  const card = page.getByTestId("request-card");
  // One stack (docs/specs/message-requests.md "One request stack"): the demo's message request
  // comes first; declining it offers Block and Report once.
  await expect(page.getByTestId("request-position")).toContainText("1 of 4");
  await page.getByRole("button", { name: /^Decline message request from/ }).click();
  await expect(page.getByRole("group", { name: /^Block or report / })).toBeVisible();
  await expect(page.getByRole("heading", { name: "Says you’ve met" })).toBeVisible();
  await expect(card).toHaveAccessibleName(/^Amina says you’ve met/);
  await expect(page.getByTestId("request-met-where")).toHaveText(/^Met at Mauerpark flea market · /);
  await expect(page.getByTestId("request-position")).toContainText("1 of 3");

  // Accept: the contact form opens prefilled, with "where you met".
  await page.getByRole("button", { name: "We’ve met: accept Amina" }).click();
  await expect(page.getByLabel("Name", { exact: true })).toHaveValue("Amina");
  await expect(page.getByRole("button", { name: /Add where you met/ })).toBeVisible();
  await page.getByRole("button", { name: "Save contact" }).click();

  // Reject the next two: silent, and the share screen's circle goes away with the last one.
  await page.goto("/people");
  await expect(card).toHaveAccessibleName(/^Sofia/);
  await page.getByRole("button", { name: /^Reject Sofia/ }).click();
  await expect(card).toHaveAccessibleName(/^Ellie/);
  let share = await openShare(page);
  // The circle opens People with the remaining card.
  await share.getByRole("button", { name: "1 person says you’ve met" }).click();
  await expect(page.getByRole("region", { name: "Share profile" })).toHaveCount(0);
  await page.getByRole("button", { name: "Reject Ellie" }).click();
  await expect(card).toHaveCount(0);
  share = await openShare(page);
  await expect(share.getByTestId("share-bottom-circle")).toHaveCount(0);
  await expect(share.getByRole("button", { name: /you’ve met$/ })).toHaveCount(0);
  await share.getByRole("button", { name: "Close share profile" }).click();

  // Settings lists them; Undo brings one back to People.
  const menu = await openSettings(page, "Privacy and security");
  // Refined: a row with the count, the list opens in a sheet.
  const refined = await inNewLook(page);
  if (refined) await menu.getByRole("button", { name: "Declined connection requests" }).click();
  const rejected = refined ? page.getByRole("dialog", { name: "Rejected requests" }) : menu.getByRole("group", { name: "Rejected requests" });
  await expect(rejected.getByRole("listitem")).toHaveCount(2);
  await rejected.getByRole("button", { name: "Undo reject: Sofia" }).click();
  await expect(rejected.getByRole("listitem")).toHaveCount(1);
  await closeSettings(page);
  await expect(card).toHaveAccessibleName(/^Sofia/);
});

test("Settings has the email notification setting for requests", async ({ page }, info) => {
  test.skip(info.project.name !== "phone");
  await page.goto("/people");
  const menu = await openSettings(page, "Notifications and reminders");
  const refined = await inNewLook(page);
  const email = refined ? menu.getByTestId("notifications-email") : menu.getByRole("group", { name: "Email notifications" });
  const toggle = email.getByRole(refined ? "switch" : "checkbox", { name: "New connection requests" });
  await expect(toggle).toBeChecked();
  if (refined) {
    // The full explanation is one tap away.
    await email.getByRole("button", { name: "Learn more" }).click();
    const more = page.getByRole("dialog").filter({ hasText: "never who it is from" }).last();
    await expect(more).toBeVisible();
    await page.keyboard.press("Escape");
    await expect(page.getByText("never who it is from")).toHaveCount(0);
  } else await expect(email).toContainText("never who it is from");
  await toggle.uncheck();
  await expect(email.getByRole("status").filter({ hasText: "Saved" })).toHaveText("Saved.");
  await expect(toggle).not.toBeChecked();
});
