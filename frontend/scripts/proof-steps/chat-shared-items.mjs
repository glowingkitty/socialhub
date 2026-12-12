// Proof steps for shared posts in chats (docs/specs/chat-shared-items.md; also driven by
// tests/flows/chat-shared-items.spec.ts): a public post shared from the feed to a chat shows as a
// post card (author, time, text, media with the AI label), tapping it opens the post full screen,
// and a met post of someone the reader hasn't met shows "This post isn't available to you".
import { expect } from "@playwright/test";

export default async function steps(page, { caption = () => {}, checkpoint = async () => {} } = {}) {
  caption("Share a public post from the feed to a chat");
  // The feed is windowed: open the post itself and share it from there.
  await page.goto(new URL("/p/studio-motion", page.url()).href);
  const post = page.getByRole("region", { name: "Post details" }).locator("article.post-card").first();
  await expect(post).toContainText("Eight seconds of colour");
  await post.getByRole("button", { name: "Share", exact: true }).click();
  const panel = post.getByRole("region", { name: "Share post" });
  await panel.getByRole("group", { name: "Recent contacts and groups" }).getByRole("button", { name: "Christopher", exact: true }).click();
  await page.waitForTimeout(500);
  await checkpoint("share-sheet");
  await panel.getByRole("button", { name: "Send", exact: true }).click();
  await expect(panel.getByRole("status").filter({ hasText: "Sent to Christopher." })).toBeVisible();

  caption("The chat shows a post card: author, time, text, the photo or video and the AI label");
  await page.goto(new URL("/?panel=chat:christopher#chats", page.url()).href);
  const chat = page.getByRole("region", { name: "Conversation with Christopher", exact: true });
  const messages = chat.getByRole("log", { name: "Messages" });
  const card = messages.getByTestId("shared-post-card").last();
  await expect(card).toBeVisible();
  await expect(card).toContainText("Lena");
  await expect(card).toContainText("Eight seconds of colour");
  await expect(card.locator(".shared-post-media > img")).toBeVisible();
  await expect(card.locator('[data-media-badge="ai"]')).toBeVisible();
  await expect(card.locator(".shared-post-audience[data-audience=public]")).toBeVisible();
  await expect(messages.locator(".chat-link-card")).toHaveCount(0);
  // Wide layouts show the chat list beside the chat: its line names the post, never the link.
  const row = page.getByRole("button", { name: /^Open conversation with Christopher/ }).first();
  if (await row.isVisible()) await expect(row).toContainText("Post by Lena");
  await card.scrollIntoViewIfNeeded();
  await page.waitForTimeout(900);
  await checkpoint("card");

  caption("Tapping the card opens the post full screen");
  await card.getByRole("button", { name: "Open post by Lena" }).click();
  const details = page.getByRole("region", { name: "Post details" });
  await expect(details.locator(".post-text")).toContainText("Eight seconds of colour");
  await page.waitForTimeout(900);
  await checkpoint("opened");

  caption("A met post of someone you haven't met: the card says nothing about it");
  await page.goto(new URL("/?panel=chat:christopher#chats", page.url()).href);
  const composer = chat.getByRole("textbox", { name: "Message", exact: true });
  await composer.fill(new URL("/p/canal-loop", page.url()).href);
  await chat.getByRole("button", { name: "Send", exact: true }).click();
  const locked = messages.getByTestId("shared-post-unavailable").last();
  await expect(locked).toHaveText("This post isn’t available to you");
  await expect(messages.locator(".message-row.own").last()).not.toContainText("Sunday loop report");
  await locked.scrollIntoViewIfNeeded();
  await page.waitForTimeout(900);
  await checkpoint("unavailable");
}
