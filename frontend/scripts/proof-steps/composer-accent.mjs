// Composer round buttons (+, camera, microphone) use the accent colour of the sticker button,
// in light and dark mode, in the chat and the post composer. Start with --hash chats.
import { expect } from "@playwright/test";

const theme = (page, value) => page.evaluate((v) => { document.documentElement.dataset.theme = v; }, value);

export default async function steps(page, { caption, checkpoint }) {
  await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
  const field = page.getByRole("textbox", { name: "Message", exact: true });
  await expect(field).toBeVisible();
  await theme(page, "light");
  await page.waitForTimeout(600);
  caption("Chat composer: +, camera and microphone in the same accent as the sticker button");
  await checkpoint("chat-light");
  await theme(page, "dark");
  await page.waitForTimeout(600);
  caption("The same in dark mode");
  await checkpoint("chat-dark");

  await page.evaluate(() => { location.hash = "posts"; });
  const post = page.locator("[data-post-composer]").first();
  await expect(post).toBeVisible();
  await theme(page, "light");
  await page.waitForTimeout(600);
  caption("Post composer: the round buttons follow the accent too");
  await checkpoint("post-light");
  await theme(page, "dark");
  await page.waitForTimeout(600);
  await checkpoint("post-dark");
  await page.waitForTimeout(600);
}
