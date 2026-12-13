export default async function steps(page, { device, caption, checkpoint }) {
  await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
  const log = page.getByRole("log", { name: "Messages" });
  const voice = log.locator('[data-message-id="voice-list-christopher"]');
  const transcript = voice.getByLabel("Transcript");
  const message = log.locator('[data-message-id="m3"] [data-message-selectable]');
  const menu = page.getByRole("dialog", { name: "Message actions" });
  const prompt = page.getByRole("dialog", { name: "Get notified when Christopher replies" });
  if (await prompt.waitFor({ timeout: 1500 }).then(() => true, () => false)) {
    await prompt.getByRole("button", { name: "Not now" }).click();
    await prompt.waitFor({ state: "hidden" });
  }

  const client = device === "phone" ? await page.context().newCDPSession(page) : null;
  async function openActions(text) {
    await text.scrollIntoViewIfNeeded();
    if (!client) {
      await text.click({ button: "right" });
    } else {
      const box = await text.boundingBox();
      await client.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: [{ x: box.x + 14, y: box.y + 8 }] });
      await menu.waitFor();
      await client.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
    }
  }

  if (!client) {
    caption("Drag to select part of a transcript. The message menu stays closed.");
    await transcript.scrollIntoViewIfNeeded();
    const box = await transcript.boundingBox();
    await page.mouse.move(box.x + 2, box.y + 8);
    await page.mouse.down();
    await page.waitForTimeout(600);
    await page.mouse.move(box.x + 122, box.y + 8, { steps: 12 });
    await page.mouse.up();
    if (!(await page.evaluate(() => getSelection()?.toString()))) throw Error("Mouse drag did not select transcript text");
    await menu.waitFor({ state: "hidden" });
    await page.waitForTimeout(1200);
  }

  caption(client ? "Touch and hold a voice message to open its actions." : "Right-click opens the message actions.");
  await openActions(transcript);
  await checkpoint?.("message-selection-actions");
  await page.waitForTimeout(1250);
  await menu.getByRole("button", { name: "Select text", exact: true }).click();
  await menu.waitFor({ state: "hidden" });
  await voice.locator("[data-message-selectable]").waitFor();
  if (await transcript.evaluate((element) => getComputedStyle(element).userSelect) !== "text") {
    throw Error("The transcript did not become selectable");
  }
  caption("Select text enables the transcript in this message.");
  await page.waitForTimeout(1400);

  caption("Tap outside to exit, then choose Select messages for whole bubbles.");
  await log.locator(".device-note").click();
  await openActions(message);
  await menu.getByRole("button", { name: "Select messages", exact: true }).click();
  await menu.waitFor({ state: "hidden" });
  await log.locator('[data-message-id="m2"]').getByRole("checkbox").click();
  await log.locator('[data-message-id="m2"]').getByRole("checkbox", { checked: true }).waitFor();
  caption("Both incoming and outgoing messages have checkboxes on the left.");
  await checkpoint?.("chat-message-selection");
  await page.waitForTimeout(1800);
}
