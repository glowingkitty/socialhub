import { expect } from "@playwright/test";

// The "+" new-chat chooser (owner, 6 Dec 2026): "New group" on top, then only people you're
// connected with (no demo filler), the newest not-yet-chatted first and regular chats last
// (src/lib/chat-candidates.ts). Demo mode: the demo's connected people.
export default async function steps(page, { caption, checkpoint }) {
  caption("Chats: the + button opens “Say hello to someone”.");
  await page.getByRole("button", { name: "Start a new chat" }).click();
  const chooser = page.getByRole("dialog", { name: "Say hello to someone" });
  await expect(chooser).toBeVisible();
  await page.waitForTimeout(900);
  caption("New group first; people you haven’t chatted with lately next; regular chats last.");
  await checkpoint("chooser");
  await page.waitForTimeout(1200);
  caption("Search by name or username.");
  await chooser.getByLabel("Search your people").pressSequentially("le", { delay: 120 });
  await page.waitForTimeout(1200);
  await checkpoint("search");
  await chooser.getByLabel("Search your people").fill("");
  await page.waitForTimeout(900);
}
