export default async function steps(page, { device, caption, checkpoint }) {
  await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
  const prompt = page.getByRole("dialog", { name: "Get notified when Christopher replies" });
  if (await prompt.waitFor({ timeout: 1500 }).then(() => true, () => false)) {
    await prompt.getByRole("button", { name: "Not now" }).click();
    await prompt.waitFor({ state: "hidden" });
  }
  const message = page.locator('[data-message-id="m3"] [data-message-selectable]');
  const menu = page.getByRole("dialog", { name: "Message actions" });
  const heart = menu.getByRole("button", { name: "Heart", exact: true });
  const chip = page.getByRole("button", { name: "Remove your ❤️ reaction (1)" });
  const touch = device === "phone" ? await page.context().newCDPSession(page) : null;

  async function open() {
    await message.scrollIntoViewIfNeeded();
    if (touch) {
      const box = await message.boundingBox();
      await touch.send("Input.dispatchTouchEvent", {
        type: "touchStart", touchPoints: [{ x: box.x + 14, y: box.y + 8 }]
      });
      await menu.waitFor();
      await touch.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
    } else {
      await message.click({ button: "right" });
    }
    await menu.waitFor();
  }

  await open();
  caption("Choose Heart from the message actions.");
  await page.waitForTimeout(1000);
  await heart.click();
  await menu.waitFor({ state: "hidden" });
  await chip.waitFor();
  caption("The heart appears on the message and the menu closes.");
  await checkpoint?.("chat-reaction-added");
  await page.waitForTimeout(1300);

  await open();
  if (await heart.getAttribute("aria-pressed") !== "true") throw Error("The heart is not marked as selected");
  caption("Choose Heart again to remove your reaction.");
  await page.waitForTimeout(900);
  await heart.click();
  await menu.waitFor({ state: "hidden" });
  await chip.waitFor({ state: "hidden" });

  await open();
  caption("Tap outside the menu to dismiss it.");
  await page.mouse.click(5, 5);
  await menu.waitFor({ state: "hidden" });
  await open();
  caption(touch ? "Swipe down to dismiss the menu." : "Escape dismisses the menu.");
  if (touch) {
    await touch.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: [{ x: 5, y: 170 }] });
    await touch.send("Input.dispatchTouchEvent", { type: "touchMove", touchPoints: [{ x: 5, y: 252 }] });
    await touch.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
  } else {
    await page.keyboard.press("Escape");
  }
  await menu.waitFor({ state: "hidden" });
  await page.waitForTimeout(1200);
}
