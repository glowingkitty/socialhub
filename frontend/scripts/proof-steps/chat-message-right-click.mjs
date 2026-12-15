// Message menu with a mouse: hovering a message shows no button; right-click opens the menu.
// On the phone a long press opens it.
export default async function steps(page, { device, caption, checkpoint }) {
  await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
  const prompt = page.getByRole("dialog", { name: "Get notified when Christopher replies" });
  if (await prompt.waitFor({ timeout: 1500 }).then(() => true, () => false)) {
    await prompt.getByRole("button", { name: "Not now" }).click();
    await prompt.waitFor({ state: "hidden" });
  }
  const menu = page.getByRole("dialog", { name: "Message actions" });
  const bubble = page.locator('[data-message-id="m3"] .bubble');
  await bubble.scrollIntoViewIfNeeded();
  const box = await bubble.boundingBox();
  const x = box.x + 30, y = box.y + box.height / 2;
  if (device === "phone") {
    const touch = await page.context().newCDPSession(page);
    caption("On touch: long-press a message.");
    await touch.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: [{ x, y }] });
    await menu.waitFor();
    await touch.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
  } else {
    await page.mouse.move(x, y, { steps: 12 });
    caption("Hovering a message: no button appears.");
    await page.waitForTimeout(1200);
    await checkpoint("hover-no-button");
    caption("Right-click opens the menu.");
    await page.mouse.click(x, y, { button: "right" });
    await menu.waitFor();
  }
  await page.waitForTimeout(1200);
  await checkpoint("menu-open");
  await page.keyboard.press("Escape");
  await menu.waitFor({ state: "hidden" });
  await page.waitForTimeout(600);
}
