import { expect, test } from "@playwright/test";
import { account, logIn, signUp } from "./backend";
import { proofCaptions } from "./proof";

test("guests can browse and dismiss signup @phone", async ({ page }, info) => {
  const captions = proofCaptions(info);
  await page.route("**/api/public/preview", (route) => route.fulfill({ json: {
    people: [
      { id: "one", username: "ana", name: "Ana", city: "Berlin" },
      { id: "two", username: "bea", name: "Bea", city: "Berlin" },
      ...Array.from({ length: 17 }, (_, index) => ({ id: `person-${index}`, username: `person${index}`, name: `Person ${index}`, city: "Berlin" })),
    ],
    posts: [{ id: "post", username: "ana", text: "Coffee in Berlin", created_at: "2026-11-24T10:00:00Z" }],
  } }));
  await page.goto("/#people");
  await expect(page.getByRole("heading", { name: "SocialHub" })).toBeVisible();
  await expect(page.getByRole("dialog")).toHaveCount(0);
  await expect(page.getByRole("button", { name: "View Ana’s public profile" })).toBeVisible();
  expect(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBe(true);
  await page.screenshot({ path: info.outputPath("guest-people.png") });
  captions.endStep("Open People as a guest and browse public profile cards.");
  expect(await page.locator(".guest-intro").evaluate((element) => element.getBoundingClientRect().top)).toBe(0);
  const controls = page.locator(".app-header button:visible").first();
  const controlBox = await controls.boundingBox();
  const bannerBox = await page.locator(".guest-intro").boundingBox();
  expect(controlBox!.y).toBeGreaterThanOrEqual(bannerBox!.y);
  expect(controlBox!.y + controlBox!.height).toBeLessThan(bannerBox!.y + bannerBox!.height);
  await page.getByRole("region", { name: "Dummy public profiles" }).getByRole("heading", { name: "Dummy data" }).scrollIntoViewIfNeeded();
  await expect.poll(() => page.locator(".guest-intro").evaluate((element) => element.getBoundingClientRect().bottom)).toBeLessThanOrEqual(0);
  await expect(page.getByRole("region", { name: "Dummy public profiles" }).getByRole("heading", { name: "Dummy data" })).toBeVisible();
  captions.endStep("Scroll past the banner to clearly labeled dummy profiles.");
  await page.getByRole("button", { name: "View Ana’s public profile" }).click();
  await expect(page.getByRole("dialog", { name: "Ana" })).toBeVisible();
  await page.keyboard.press("Escape");
  await page.getByRole("button", { name: "Sign up", exact: true }).click();
  await expect(page.getByRole("form", { name: "Sign up" })).toBeVisible();
  captions.endStep("Open signup only after choosing the banner button.");
  await page.getByRole("dialog", { name: "SocialHub account" }).getByRole("button", { name: "Close" }).click();
  await expect(page.getByRole("dialog")).toHaveCount(0);
  await page.getByRole("navigation", { name: "Main navigation" }).getByRole("link", { name: "Posts" }).click();
  await expect(page.getByText("Coffee in Berlin")).toBeVisible();
  await expect(page.getByRole("region", { name: "Dummy public posts" }).getByRole("heading", { name: "Dummy data" })).toBeVisible();
  captions.endStep("Close signup and keep browsing recent public posts.");
  await captions.save();
});

test("guests can edit contacts, exchange encrypted messages and upgrade the same identity @phone", async ({ page, browser }, info) => {
  const captions = proofCaptions(info);
  const other = await browser.newPage();
  try {
    await page.goto("/#people");
    await page.getByRole("button", { name: "Add contact", exact: true }).click();
    await page.getByRole("button", { name: "Add a contact manually" }).click();
    await page.getByRole("textbox", { name: "Name", exact: true }).fill("Ari Guest");
    await page.getByRole("button", { name: "Save contact", exact: true }).click();
    await expect(page.getByRole("button", { name: "Encrypted chat", exact: true })).toBeVisible();
    await page.getByRole("button", { name: /edit contact/i }).click();
    await page.getByRole("textbox", { name: "Name", exact: true }).fill("Ari Edited");
    await page.getByRole("button", { name: /save changes|save contact/i }).click();
    await expect(page.getByRole("heading", { name: "Ari Edited" })).toBeVisible();
    captions.endStep("Create and edit a private contact before signing up.");

    await page.goto("/#people");
    await expect(page.getByRole("button", { name: "Sign up to sync" })).toBeVisible();
    await page.screenshot({ path: info.outputPath("guest-sync.png") });
    await page.getByRole("button", { name: "Ari Edited" }).click();
    await page.getByRole("button", { name: "Encrypted chat", exact: true }).click();

    await other.goto("/#chats");
    await other.getByRole("button", { name: "Connect for encrypted chat" }).click();
    const otherDialog = other.getByRole("dialog", { name: "Connect for encrypted chat" });
    await otherDialog.getByRole("button", { name: "Generate connection code" }).click();
    const code = otherDialog.getByLabel("My connection code");
    await expect(code).toBeVisible();
    const dialog = page.getByRole("dialog", { name: "Connect for encrypted chat" });
    await dialog.getByLabel("Their connection code").fill(await code.inputValue());
    await dialog.getByRole("button", { name: "Send connection request" }).click();
    await otherDialog.getByRole("button", { name: /Accept request from Guest/ }).click();
    await otherDialog.getByRole("button", { name: "Close" }).click();
    await dialog.getByRole("combobox", { name: "Link this contact to a confirmed connection" }).selectOption({ index: 1 });
    await dialog.getByRole("button", { name: "Link and open chat" }).click();
    await expect(page.getByText("End-to-end encrypted conversation")).toBeVisible();
    await page.getByRole("textbox", { name: "Message", exact: true }).fill("Encrypted hello from Ari’s contact");
    await page.getByRole("button", { name: "Send", exact: true }).click();
    await expect(page.getByText("Encrypted hello from Ari’s contact")).toBeVisible();
    await other.getByText(/^Guest [0-9a-f]{8}$/).first().click();
    await expect(other.getByText("Encrypted hello from Ari’s contact")).toBeVisible();
    await page.screenshot({ path: info.outputPath("guest-encrypted-chat.png") });
    captions.endStep("Confirm an in-person connection and send an encrypted message to a second guest.");

    const a = account("guestupgrade");
    await signUp(page, a);
    await expect(page.getByRole("button", { name: /Ari Edited/ }).first()).toBeVisible();
    await page.goto("/#chats");
    await page.getByText(/^Guest [0-9a-f]{8}$/).first().click();
    await expect(page.getByText("Encrypted hello from Ari’s contact")).toBeVisible();
    const fresh = await browser.newPage();
    try {
      await logIn(fresh, a);
      await expect(fresh.getByRole("button", { name: /Ari Edited/ }).first()).toBeVisible();
    } finally {
      await fresh.close();
    }
    captions.endStep("Upgrade to a verified account. The contact syncs and the existing encrypted conversation stays accessible.");
    await captions.save();
  } finally {
    await other.close();
  }
});
