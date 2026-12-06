// Disappearing messages (owner, 6 Dec 2026; docs/specs/disappearing-messages.md), the demo:
// the line at the top of the chat, the picker, the system line, a 30 s message that vanishes,
// and the setting in chat info next to Block.
import { expect } from "@playwright/test";

export default async function steps(page, { caption, checkpoint }) {
  await page.goto(new URL("/#chats", page.url()).href);
  await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
  const log = page.getByRole("log", { name: "Messages" });
  await log.waitFor();
  await log.getByTestId("disappearing-top").scrollIntoViewIfNeeded();
  caption("The top of the chat says whether messages disappear");
  await page.waitForTimeout(1200);
  await checkpoint?.("top-line-off");

  await log.getByTestId("disappearing-top").click();
  const picker = page.getByRole("dialog", { name: "Disappearing messages" });
  await expect(picker).toBeVisible();
  caption("Tap it: Off, 30 seconds … 4 weeks");
  await page.waitForTimeout(1200);
  await checkpoint?.("picker");
  await picker.getByRole("radio", { name: "30 seconds" }).click();

  await page.getByRole("textbox", { name: "Message", exact: true }).fill("This one disappears in 30 seconds");
  await page.getByRole("button", { name: "Send", exact: true }).click();
  caption("Everyone sees the change; new messages show a timer");
  await page.waitForTimeout(1500);
  await checkpoint?.("timer-on");

  await page.getByRole("button", { name: "Chat info" }).click();
  caption("Chat info: Disappearing messages, next to Block");
  await page.waitForTimeout(1200);
  await checkpoint?.("chat-info");
  await page.getByRole("button", { name: /^Back to the chat/ }).click();

  caption("30 seconds later the message is gone");
  await expect(log.getByText("This one disappears in 30 seconds")).toHaveCount(0, { timeout: 40_000 });
  await page.waitForTimeout(1200);
  await checkpoint?.("vanished");
}
