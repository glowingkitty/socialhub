// Proof steps for space and event mentions in chats (docs/specs/chat-mentions.md; also driven by
// tests/flows/chat-mentions.spec.ts): "@" opens the picker above the composer with your saved
// space and the event you're going to first, typing filters, picking inserts "@Name", the sent
// message shows cards, a received mention opens the space page, and an unknown one says
// "not available".
import { expect } from "@playwright/test";

export default async function steps(page, { caption = () => {}, checkpoint = async () => {} } = {}) {
  await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
  const messages = page.getByRole("log", { name: "Messages" });
  await messages.waitFor();
  const composer = page.getByRole("textbox", { name: "Message", exact: true });
  const picker = page.getByRole("listbox", { name: "Mention a space, event or project" });

  caption("Type @ in a chat: spaces and events appear, yours first");
  await composer.click();
  await composer.pressSequentially("Want to come to @", { delay: 40 });
  await expect(picker).toBeVisible();
  await expect(picker.getByRole("group", { name: "Spaces" }).getByRole("option").first()).toContainText("The Open Studio");
  await expect(picker.getByRole("group", { name: "Events" }).getByRole("option").first()).toContainText("Sunday Drawing Circle");
  await page.waitForTimeout(900);
  await checkpoint("picker");

  caption("Typing filters the list; pick one to insert it");
  await composer.pressSequentially("draw", { delay: 70 });
  await expect(picker.getByRole("option").first()).toContainText("Sunday Drawing Circle");
  await page.waitForTimeout(700);
  await checkpoint("filtered");
  await picker.getByRole("option", { name: /Sunday Drawing Circle/ }).click();
  await expect(composer).toHaveValue("Want to come to @Sunday Drawing Circle ");
  await composer.pressSequentially("at @stud", { delay: 50 });
  await page.keyboard.press("Enter");
  await expect(composer).toHaveValue("Want to come to @Sunday Drawing Circle at @The Open Studio ");
  await expect(picker).toBeHidden();
  await page.waitForTimeout(600);
  await checkpoint("draft");

  caption("The message shows each mention as a card with its date or area");
  await page.getByRole("button", { name: "Send", exact: true }).click();
  const own = messages.locator(".message-row.own").last();
  await expect(own.getByRole("button", { name: "Open event Sunday Drawing Circle" }).last()).toBeVisible();
  await expect(own.getByRole("button", { name: "Open space The Open Studio" }).last()).toBeVisible();
  await page.waitForTimeout(1200);
  await checkpoint("sent");

  caption("A mention someone sent you opens the space page");
  // Christopher's reply arrives (demo: written into this browser's demo chat, then reloaded).
  await page.evaluate(() => {
    const key = "socialhub-ui-demo-v1";
    // The demo state is sealed (lib/secure-store.ts): read it through the test hook; a value in
    // clear localStorage is moved into the sealed store on the next load.
    const data = JSON.parse(globalThis.__shStored ? globalThis.__shStored(key) : localStorage.getItem(key));
    const chat = data.conversations.find((entry) => entry.id === "christopher" || entry.personIds?.[0] === "christopher");
    chat.messages.push({
      id: "mention-reply", authorId: "christopher", time: "18:05", sentAt: new Date().toISOString(),
      text: "Yes! Also try @xHain Hack & Makespace, and @Members’ Winter Supper if you can get in.",
      mentions: [
        { kind: "space", id: "xhain", name: "xHain Hack & Makespace", area: "Grünberger Straße 16, Berlin" },
        { kind: "event", id: "private-winter-supper", name: "Members’ Winter Supper", startsAt: "2026-12-18T19:00:00Z", area: "Common Ground Café" },
      ],
    });
    localStorage.setItem(key, JSON.stringify(data));
  });
  await page.reload();
  const received = page.getByRole("log", { name: "Messages" }).locator(".message-row:not(.own)").last();
  await expect(received.getByRole("button", { name: "Open space xHain Hack & Makespace" }).last()).toBeVisible();
  await received.scrollIntoViewIfNeeded();
  await page.waitForTimeout(900);
  await checkpoint("received");
  await received.getByRole("button", { name: "Open space xHain Hack & Makespace" }).last().click();
  await expect(page.getByRole("heading", { name: "xHain Hack & Makespace" }).first()).toBeVisible();
  await page.waitForTimeout(1200);
  await checkpoint("space-page");

  caption("Something you can't see, like a private event, says so");
  await page.goBack();
  const again = page.getByRole("log", { name: "Messages" }).locator(".message-row:not(.own)").last();
  await again.getByRole("button", { name: "Open event Members’ Winter Supper" }).last().click();
  await expect(page.getByRole("heading", { name: "This event isn’t available" })).toBeVisible();
  await page.waitForTimeout(1200);
  await checkpoint("unavailable");
}
