// Proof: where you met in Chats, the header on one line, and the guest's locked-attach tooltip.
const pause = (page, ms) => page.waitForTimeout(ms);

export default async function steps(page, { caption, checkpoint }) {
  caption("Chats show where you met: a muted place after the name");
  await page.getByRole("button", { name: /^Open conversation with Lena/ }).first().waitFor();
  await pause(page, 1400);
  await checkpoint?.("list");
  caption("Search finds a chat by the place");
  await page.keyboard.press("Control+f");
  await page.getByRole("textbox", { name: "Search chats", exact: true }).fill("Garden");
  await pause(page, 1400);
  await checkpoint?.("search");
  await page.keyboard.press("Escape");
  caption("The header: back link, person and calls on one line; Met at … · View profile");
  await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
  await page.getByRole("log", { name: "Messages" }).waitFor();
  await pause(page, 1500);
  await checkpoint?.("header");
  caption("A guest's attach button: one plain circle; the reason shows for 3 seconds");
  await page.goto(new URL(page.url()).origin + "/dev/preview/MessageComposer?chrome=0&palette=terracotta&variant=locked&width=" + page.viewportSize().width);
  await page.locator('[data-preview-ready="true"]').waitFor();
  await page.getByRole("button", { name: /^Attach a/ }).click({ force: true });
  await pause(page, 900);
  await checkpoint?.("hint");
  await pause(page, 3200);
  await checkpoint?.("hint-gone");
}
