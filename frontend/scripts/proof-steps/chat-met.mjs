const pause = (page, ms) => page.waitForTimeout(ms);

export default async function steps(page, { caption, checkpoint }) {
  caption("Chat list: name and last message only, no meeting place");
  await page.getByRole("button", { name: /^Open conversation with Lena/ }).first().waitFor();
  await pause(page, 1800);
  await checkpoint?.("list");
  caption("Under the name in a chat: the rough last-seen label");
  await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
  await page.getByTestId("chat-last-seen").waitFor();
  await pause(page, 1800);
  await checkpoint?.("header");
}
