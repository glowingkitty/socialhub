import { expect, test } from "@playwright/test";

const openChat = async (page: import("@playwright/test").Page) => {
  await page.goto("/#chats");
  await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
  return page.getByRole("log", { name: "Messages" });
};

test("mouse hold and drag select text without opening message actions", async ({ page, isMobile }) => {
  test.skip(isMobile, "Mouse-only interaction");
  const log = await openChat(page);
  const text = log.getByText(/^Perfect. I’ll save you a seat/);
  const box = (await text.boundingBox())!;
  const y = box.y + 8;
  const menu = page.getByRole("dialog", { name: "Message actions" });
  await page.mouse.move(box.x + 3, y);
  await page.mouse.down();
  // Hold longer than the touch gesture before dragging to expose input-type collisions.
  await page.waitForTimeout(600);
  await expect(menu).toHaveCount(0);
  await page.mouse.move(box.x + 65, y, { steps: 8 });
  await page.mouse.up();
  expect(await page.evaluate(() => getSelection()?.toString())).toMatch(/Perfect/);
  await expect(menu).toHaveCount(0);
  await text.click({ button: "right" });
  await expect(menu).toBeVisible();
  await page.keyboard.press("Escape");
  await expect(menu).toHaveCount(0);
  // With a mouse the menu opens only by right-click: hovering shows no button (Marco, 15 Dec 2026).
  await text.hover();
  await expect(text.locator("xpath=ancestor::div[@data-message-id]").getByRole("button", { name: "Message actions" })).toHaveCount(0);
});

test.describe("touch input", () => {
  test.use({ hasTouch: true, isMobile: true });

  test("touch selects only the chosen text, and message checkboxes stay left of both bubbles", async ({ page }, testInfo) => {
    test.skip(testInfo.project.name !== "phone", "Touch interaction at the phone viewport");
    const log = await openChat(page);
    const incoming = log.locator('[data-message-id="m3"]');
    const outgoing = log.locator('[data-message-id="m2"]');
    const text = incoming.locator("[data-message-selectable]");
    const menu = page.getByRole("dialog", { name: "Message actions" });
    const client = await page.context().newCDPSession(page);
    async function hold() {
      const box = (await text.boundingBox())!;
      await client.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: [{ x: box.x + 12, y: box.y + 8 }] });
      await expect(menu).toBeVisible();
      await client.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
    }

    await expect(incoming).toHaveCSS("user-select", "none");
    await hold();
    await menu.getByRole("button", { name: "Select text", exact: true }).tap();
    await expect(text).toHaveCSS("user-select", "text");
    await expect(outgoing).toHaveCSS("user-select", "none");
    await expect(menu).toHaveCount(0);
    await expect(log.locator("[data-selecting-text]")).toHaveCount(1);
    await log.locator(".device-note").tap();
    await expect(log.locator("[data-selecting-text]")).toHaveCount(0);

    await hold();
    await menu.getByRole("button", { name: "Select messages", exact: true }).tap();
    const first = incoming.getByRole("checkbox");
    const second = outgoing.getByRole("checkbox");
    await expect(first).toHaveAttribute("aria-checked", "true");
    await expect(second).toHaveAttribute("aria-checked", "false");
    const boxes = await Promise.all([first, second, incoming.locator(".bubble"), outgoing.locator(".bubble")].map((item) => item.boundingBox()));
    expect(boxes[0]!.x).toBe(boxes[1]!.x);
    expect(boxes[0]!.x + boxes[0]!.width).toBeLessThan(boxes[2]!.x);
    expect(boxes[1]!.x + boxes[1]!.width).toBeLessThan(boxes[3]!.x);
    await second.tap();
    await expect(second).toHaveAttribute("aria-checked", "true");
  });
});


test("the voice transcript matches message text size and can be selected independently", async ({ page }) => {
  await page.goto("/dev/preview/pages/ChatsPage?chrome=0&variant=voiceList");
  await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
  const voice = page.locator('[data-message-id="voice-list-christopher"]');
  const menu = page.getByRole("dialog", { name: "Message actions" });
  const transcript = voice.getByLabel("Transcript");
  const regularText = page.locator('[data-message-id="m3"] [data-message-selectable]');
  await expect(transcript).toBeVisible();
  expect(await transcript.evaluate((element) => getComputedStyle(element).fontSize))
    .toBe(await regularText.evaluate((element) => getComputedStyle(element).fontSize));
  await voice.press("Shift+F10");
  await menu.getByRole("button", { name: "Select text", exact: true }).click();
  await expect(voice).toHaveAttribute("data-selecting-text", "true");
  await expect(transcript).toHaveCSS("user-select", "text");
  await expect(regularText).toHaveCSS("user-select", "none");
  await page.keyboard.press("Escape");
  await expect(voice).not.toHaveAttribute("data-selecting-text", "true");
});
