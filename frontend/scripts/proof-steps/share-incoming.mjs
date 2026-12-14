import { expect } from "@playwright/test";

// Sharing into SocialHub (docs/specs/share-extension.md): a link to a chat, then an event link.
// The share target's service worker keeps the form in the `socialhub-share` cache; this puts one
// there the same way.
async function share(page, fields) {
  const id = await page.evaluate(async (fields) => {
    const form = new FormData();
    for (const [name, value] of Object.entries(fields)) form.set(name, value);
    const key = crypto.randomUUID();
    await (await caches.open("socialhub-share")).put(`/share-target/${key}`, new Response(form));
    return key;
  }, fields);
  await page.goto(new URL(`/?share=${id}#chats`, page.url()).href);
  const sheet = page.getByRole("dialog", { name: "Share to SocialHub" });
  await expect(sheet).toBeVisible();
  return sheet;
}

export default async function (page, { caption, checkpoint }) {
  let sheet = await share(page, { title: "Balcony tomatoes", url: "https://example.org/balcony-tomatoes" });
  caption("A link shared from another app opens Share to SocialHub.");
  await checkpoint("sheet");
  await page.waitForTimeout(1500);
  await sheet.getByRole("searchbox", { name: "Search chats, groups and channels" }).pressSequentially("christ", { delay: 80 });
  await sheet.getByRole("button", { name: /^Christopher, / }).click();
  await sheet.getByRole("textbox", { name: "Add a message (optional)" }).pressSequentially("Look at this", { delay: 60 });
  caption("One list of chats, most recent first. The message and Send stay at the bottom.");
  await checkpoint("chat-selected");
  await page.waitForTimeout(1200);
  await sheet.getByRole("button", { name: "Send", exact: true }).click();
  const log = page.getByRole("region", { name: "Conversation with Christopher", exact: true }).getByRole("log", { name: "Messages" });
  await expect(log.locator('[data-component="ChatLinkCard"]').last()).toContainText("Balcony tomatoes");
  caption("The message, then the link with its card, built on this device and end-to-end encrypted.");
  await checkpoint("sent");
  await page.waitForTimeout(1800);

  sheet = await share(page, { title: "Winter makers meetup", text: "https://lu.ma/winter-makers" });
  caption("An event page link offers New event first.");
  await checkpoint("event-choice");
  await page.waitForTimeout(1500);
  await sheet.getByRole("button", { name: "Continue", exact: true }).click();
  const composer = page.locator('[data-component="EventComposer"]');
  await expect(composer.getByRole("textbox", { name: "Event name" })).toHaveValue("Winter makers meetup");
  caption("The event composer opens with the link and title to check.");
  await checkpoint("event-composer");
  await page.waitForTimeout(2000);
}
