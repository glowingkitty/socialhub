import { expect } from "@playwright/test";

// Asking for notifications in context (docs/specs/notification-permission.md): the explanation
// card after the first message, the Chats banner after "Not now", and the reminder card after
// the first post. Headless Chromium can't grant: a stand-in Notification answers "default".
export default async function notificationAsk(page, { caption, checkpoint }) {
  await page.addInitScript(() => {
    localStorage.setItem("socialhub-test-notification-ask", "1");
    window.Notification = class {
      static get permission() { return sessionStorage.getItem("fake-permission") ?? "default"; }
      static async requestPermission() { sessionStorage.setItem("fake-permission", "denied"); return "denied"; }
    };
  });
  await page.reload();
  const at = (where) => new URL(where, page.url()).href;
  const card = page.locator('[data-component="NotificationAskCard"]');
  const field = page.getByRole("textbox", { name: "Message", exact: true });

  caption("Opening SocialHub asks nothing.");
  await expect(page.getByRole("button", { name: "Start a new chat" })).toBeVisible();
  await expect(card).toHaveCount(0);
  await page.waitForTimeout(900);
  await checkpoint("no-card-on-load");

  caption("The first message: a card explains why notifications matter, with the chat's name.");
  await page.getByRole("button", { name: "Start a new chat" }).click();
  await page.getByRole("dialog", { name: "Say hello to someone" }).getByRole("button", { name: /^Marco/ }).click();
  await field.fill("Hi Marco! Coffee on Friday?");
  await page.getByRole("button", { name: "Send", exact: true }).click();
  await expect(page.getByRole("dialog", { name: /^Get notified when Marco.* replies$/ })).toBeVisible();
  await page.waitForTimeout(1200);
  await checkpoint("explain-message");

  caption("Not now: the chat list keeps a small banner to turn them on later.");
  await card.getByRole("button", { name: "Not now" }).click();
  await page.goto(at("/chats"));
  await expect(page.getByRole("region", { name: "Notifications are off" })).toBeVisible();
  await page.waitForTimeout(1200);
  await checkpoint("chats-banner");

  caption("The first post: one reminder card, never twice.");
  await page.goto(at("/#posts"));
  const composer = page.getByRole("form", { name: "Create a post" });
  await composer.getByRole("textbox", { name: "Your post" }).fill("Saturday market haul");
  await composer.getByRole("button", { name: "Post", exact: true }).click();
  await expect(page.getByRole("dialog", { name: "Get notified when someone comments" })).toBeVisible();
  await page.waitForTimeout(1200);
  await checkpoint("remind-post");
  await card.getByRole("button", { name: "Not now" }).click();
  await page.waitForTimeout(600);
}
