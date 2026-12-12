// Proof (demo People page): the one request stack (docs/specs/message-requests.md "One request
// stack"). Run with: node frontend/scripts/proof-capture.mjs --name people-requests --hash people \
//   --steps frontend/scripts/proof-steps/people-requests.mjs
// The demo fixtures have a message request (Jonas) and three "says you've met" requests.
import { expect } from "@playwright/test";

const pause = (page, ms) => page.waitForTimeout(ms);

async function swipe(page, testId, dx) {
  const box = await page.getByTestId(testId).boundingBox();
  const x = box.x + box.width / 2, y = box.y + box.height * 0.7;
  await page.mouse.move(x, y);
  await page.mouse.down();
  for (let i = 1; i <= 14; i++) {
    await page.mouse.move(x + (dx * i) / 14, y + 3);
    await pause(page, 24);
  }
  await page.mouse.up();
}

export default async function steps(page, { caption, checkpoint }) {
  const stack = page.getByRole("region", { name: "Requests" });
  await stack.waitFor();
  await stack.scrollIntoViewIfNeeded();
  const message = page.getByTestId("message-request-card");
  await expect(message).toBeVisible();
  await expect(page.getByTestId("request-position")).toContainText("1 of 4");
  caption("One request stack: one card at a time, the others peek behind it, 1 of 4.");
  await pause(page, 1600);
  await checkpoint?.("stack");

  caption("Report and Block sit in the card's … menu, not under the message.");
  await page.getByRole("button", { name: /^More options for / }).click();
  await expect(page.getByRole("menu", { name: /^More options for / })).toBeVisible();
  await pause(page, 1400);
  await checkpoint?.("menu");
  await page.keyboard.press("Escape");
  await expect(page.getByRole("menu")).toHaveCount(0);
  await pause(page, 500);

  caption("Swipe left declines; the next card moves forward.");
  await swipe(page, "message-request-card", -180);
  const follow = page.getByRole("group", { name: /^Block or report / });
  await expect(follow).toBeVisible();
  caption("Right after declining: block or report them, once.");
  await pause(page, 1600);
  await checkpoint?.("follow-up");

  const meet = page.getByTestId("request-card");
  await expect(meet).toBeVisible();
  await expect(page.getByTestId("request-met-where")).toBeVisible();
  await expect(page.getByTestId("request-position")).toContainText("1 of 3");
  caption("Says you've met, with where and when.");
  await pause(page, 1600);
  await checkpoint?.("says-met");

  caption("Swipe right accepts: where you met comes next.");
  await swipe(page, "request-card", 180);
  await page.getByRole("textbox", { name: "Name", exact: true }).waitFor();
  await pause(page, 1400);
}
