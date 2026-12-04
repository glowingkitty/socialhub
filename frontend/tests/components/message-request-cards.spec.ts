import { expect, test, type Page } from "@playwright/test";

// "Wants to message you" (docs/specs/message-requests.md): its own stack with the first message
// under the card, accept right, decline left, buttons outside the card, keys, "N more requests",
// Report and Block. And the sheet that writes a request.

const actions = (page: Page) => page.evaluate(() => (window as unknown as { __messageRequestActions?: string[] }).__messageRequestActions ?? []);

test("a message request card is distinct from 'say you've met' and shows the first message", async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await page.goto("/dev/preview/MessageRequestCards?chrome=0");
  await expect(page.getByRole("heading", { name: "Wants to message you" })).toBeVisible();
  await expect(page.getByRole("heading", { name: "These people say you’ve met" })).toHaveCount(0);
  const card = page.getByTestId("message-request-card");
  await expect(card).toHaveAccessibleName("Jonas wants to message you.");
  await expect(card).toHaveAttribute("aria-roledescription", "message request");
  await expect(card).toContainText("Message request · Berlin");
  await expect(page.getByTestId("message-request-text")).toHaveText("Hi! Our Sunday canal loop passes your street. Want to join us this week?");
  const box = (await card.boundingBox())!;
  const decline = (await page.getByRole("button", { name: "Decline message request from Jonas" }).boundingBox())!;
  const accept = (await page.getByRole("button", { name: "Accept message request from Jonas" }).boundingBox())!;
  expect(decline.x + decline.width).toBeLessThanOrEqual(box.x);
  expect(accept.x).toBeGreaterThanOrEqual(box.x + box.width);
  await expect(page.getByText("2 more requests")).toBeVisible();
  await expect(page.getByRole("button", { name: "Report" })).toBeVisible();
  await expect(page.getByRole("button", { name: "Block" })).toBeVisible();
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(390);
});

test("accept, decline by button and key, one card after another", async ({ page }) => {
  await page.goto("/dev/preview/MessageRequestCards?chrome=0");
  await page.getByRole("button", { name: "Accept message request from Jonas" }).click();
  await expect(page.getByTestId("message-request-card")).toHaveAccessibleName(/^Mika/);
  await expect(page.getByText("1 more request")).toBeVisible();
  await page.getByTestId("message-request-card").focus();
  await page.keyboard.press("ArrowLeft");
  await expect(page.getByTestId("message-request-card")).toHaveAccessibleName(/^Sam/);
  await expect(page.getByText("Declined Mika. You can undo this in Settings.")).toBeVisible();
  // Without a city the card just says it is a message request.
  await expect(page.getByTestId("message-request-card")).toContainText("Message request");
  await page.keyboard.press("ArrowRight");
  await expect(page.getByTestId("message-request-card")).toHaveCount(0);
  expect(await actions(page)).toEqual(["accept:m1", "decline:m2", "accept:m3"]);
});

test("a request chat's composer is text only, then waits in place of the composer", async ({ page }) => {
  // Message requests use the regular chat (lib/request-chats.ts): no separate dialog.
  await page.goto("/dev/preview/RequestComposer?chrome=0");
  await expect(page.getByTestId("request-chat-hint")).toHaveText(
    "Jonas hasn’t met you yet: your first message goes as a request (text only, up to 500 characters).");
  await expect(page.getByRole("textbox").first()).toBeVisible();
  await expect(page.getByRole("dialog")).toHaveCount(0);
  await page.goto("/dev/preview/RequestComposer?chrome=0&variant=waiting");
  await expect(page.getByTestId("request-chat-waiting")).toHaveText(
    "Request sent · waiting for Jonas. You can write more once they accept.");
  await expect(page.getByRole("textbox")).toHaveCount(0);
});
