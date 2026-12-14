// Marco, 14 Dec 2026: the long-press menu is never cut off; long messages show a faded preview.
const long = Array.from({ length: 40 }, (_, index) => `Line ${index + 1}: the repair café needs tables, tools and tea.`).join(" ");

export default async function steps(page, { device, caption, checkpoint }) {
  await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
  const prompt = page.getByRole("dialog", { name: "Get notified when Christopher replies" });
  if (await prompt.waitFor({ timeout: 1500 }).then(() => true, () => false)) {
    await prompt.getByRole("button", { name: "Not now" }).click();
    await prompt.waitFor({ state: "hidden" });
  }
  const menu = page.getByRole("dialog", { name: "Message actions" });
  const touch = device === "phone" ? await page.context().newCDPSession(page) : null;

  async function open(target) {
    await target.scrollIntoViewIfNeeded();
    if (touch) {
      const box = await target.boundingBox();
      // A bubble taller than the screen: touch a visible part of it.
      const y = Math.min(Math.max(box.y + 14, 160), box.y + box.height - 14);
      await touch.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: [{ x: box.x + 20, y }] });
      await menu.waitFor();
      await touch.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
    } else {
      const box = await target.boundingBox();
      await page.mouse.click(box.x + 20, Math.min(Math.max(box.y + 14, 160), box.y + box.height - 14), { button: "right" });
    }
    await menu.waitFor();
  }

  await open(page.locator('[data-message-id="m3"] .bubble'));
  caption("A short message: it stays in place, the whole menu fits.");
  await page.waitForTimeout(1300);
  await checkpoint?.("menu-short-message");
  await page.mouse.click(5, 5);
  await menu.waitFor({ state: "hidden" });
  await page.waitForTimeout(500);

  await page.getByRole("textbox", { name: "Message", exact: true }).fill(long);
  await page.getByRole("button", { name: "Send", exact: true }).click();
  const sent = page.getByRole("log", { name: "Messages" }).locator(".chat-message-row").filter({ hasText: "Line 40:" }).last().locator(".bubble");
  await sent.waitFor();
  caption("A very long message.");
  await page.waitForTimeout(900);
  await open(sent);
  caption("Its preview is shortened with a fade; the whole menu is visible above the tab bar.");
  await page.waitForTimeout(1600);
  await checkpoint?.("menu-long-message");
  const panel = menu.locator(".chat-message-menu");
  if (await panel.evaluate((node) => node.scrollHeight > node.clientHeight + 1)) {
    caption("When the menu still doesn't fit, it scrolls, with a fade where there is more.");
    await panel.evaluate((node) => node.scrollTo({ top: node.scrollHeight, behavior: "smooth" }));
    await page.waitForTimeout(1200);
  }
  caption("Every item is reachable: Select messages.");
  await menu.getByRole("button", { name: "Select messages" }).click();
  await menu.waitFor({ state: "hidden" });
  await page.waitForTimeout(1200);
}
