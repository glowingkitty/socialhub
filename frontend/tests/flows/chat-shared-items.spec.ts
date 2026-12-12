import { expect, test } from "@playwright/test";
// @ts-expect-error The proof steps are plain JavaScript shared with proof-capture.mjs.
import steps from "../../scripts/proof-steps/chat-shared-items.mjs";

test("a shared post shows as a post card that opens the post; a post you may not see stays neutral", async ({ page }) => {
  await page.goto("/#posts");
  await steps(page);
});

test("a shared event shows its mention card and opens the event", async ({ page }) => {
  await page.goto("/?panel=chat:christopher#chats");
  const chat = page.getByRole("region", { name: "Conversation with Christopher", exact: true });
  const composer = chat.getByRole("textbox", { name: "Message", exact: true });
  await composer.fill(new URL("/?panel=space:garden#spaces", page.url()).href);
  await chat.getByRole("button", { name: "Send", exact: true }).click();
  const card = chat.getByRole("log", { name: "Messages" }).locator(".mention-card").last();
  await expect(card).toContainText("Neighbourhood Garden");
  await card.click();
  await expect(page).toHaveURL(/panel=space(:|%3A)garden/);
});
