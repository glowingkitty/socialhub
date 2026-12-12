import { expect } from "@playwright/test";

export default async function steps(page, { caption, checkpoint }) {
  const tabs = page.getByRole("navigation", { name: "Main navigation" });
  const switchTo = (name) => tabs.getByRole("link", { name, exact: true }).click();
  const chat = page.getByRole("region", { name: "Conversation with Friday Makers" });
  const log = chat.getByRole("log", { name: "Messages" });
  const draft = chat.getByRole("textbox", { name: "Message", exact: true });
  const text = "I can bring the spare lamp.";
  await page.getByRole("button", { name: /^Open conversation with Friday Makers/ }).click();
  caption("Write a draft and scroll up to read older messages.");
  await draft.fill(text);
  await draft.blur();
  await expect.poll(() => log.evaluate(el => el.scrollHeight - el.clientHeight)).toBeGreaterThan(40);
  await log.hover();
  await page.mouse.wheel(0, -180);
  await expect.poll(() => log.evaluate(el => el.scrollTop)).toBeGreaterThanOrEqual(0);
  await log.evaluate(el => { el.scrollTop = 24; });
  await expect.poll(() => log.evaluate(el => el.scrollTop)).toBe(24);
  await checkpoint("chat-before");

  caption("Switch to Posts, then back to Chats.");
  await switchTo("Posts");
  await expect(tabs.getByRole("link", { name: "Posts", exact: true })).toHaveAttribute("aria-current", "page");
  if (page.viewportSize().width >= 900) await expect(chat).toBeVisible();
  else await expect(chat).toHaveCount(0);
  await checkpoint("posts");
  await switchTo("Chats");
  await expect(draft).toHaveValue(text);
  await expect.poll(() => log.evaluate(el => el.scrollTop)).toBe(24);
  caption("The conversation, reading position and unsent draft are still there.");
  await checkpoint("chat-returned");
}
