import { expect, test } from "@playwright/test";

test("the full-screen composer shows the real retention and makes each selected photo accessible", async ({ page }) => {
  await page.goto("/dev/preview/ChatMediaComposer?chrome=0");
  const composer = page.getByRole("dialog", { name: "Send to Friday Makers" });
  await expect(composer.getByText("Kept for 7 days", { exact: true })).toBeVisible();
  await expect(composer.getByRole("img", { name: "Photo preview" })).toBeVisible();
  await composer.getByRole("button", { name: "Preview attachment 2" }).click();
  await expect(composer.getByRole("button", { name: "Preview attachment 2" })).toHaveAttribute("aria-pressed", "true");
  const stage = composer.locator(".chat-media-stage");
  await stage.dispatchEvent("pointerdown", { clientX: 70, pointerType: "touch", pointerId: 1 });
  await stage.dispatchEvent("pointerup", { clientX: 170, pointerType: "touch", pointerId: 1 });
  await expect(composer.getByRole("button", { name: "Preview attachment 1" })).toHaveAttribute("aria-pressed", "true");
  await composer.getByRole("button", { name: "Crop and rotate" }).click();
  await expect(page.getByRole("dialog").last().getByRole("tab", { name: "Crop and rotate" })).toBeVisible();
  await page.keyboard.press("Escape");
  await composer.getByRole("button", { name: "Draw" }).click();
  await expect(composer.getByRole("button", { name: "Undo drawing" })).toBeDisabled();
  await composer.getByRole("button", { name: "Media timer" }).click();
  await composer.getByRole("button", { name: "View once" }).click();
  await expect(composer.getByText(/still take screenshots/)).toBeVisible();
  await expect(composer.getByRole("textbox", { name: "Caption" })).toBeVisible();
  await composer.getByRole("button", { name: "Remove attachment 2" }).click();
  await expect(composer.getByRole("button", { name: "Preview attachment 2" })).toHaveCount(0);
});

test("message actions can be opened by right click and the full emoji catalogue is searchable", async ({ page }) => {
  await page.goto("/dev/preview/ChatMessageActions?chrome=0");
  await page.getByText("The workshop opens at six.").click({ button: "right" });
  const menu = page.getByRole("dialog", { name: "Message actions" });
  await expect(menu.getByRole("button", { name: "Reply" })).toBeVisible();
  await expect(menu.getByRole("button", { name: "Edit" })).toBeVisible();
  await menu.getByRole("button", { name: "Choose another emoji" }).click();
  await menu.getByRole("textbox", { name: "Search emoji" }).fill("turtle");
  await menu.getByRole("button", { name: "turtle" }).click();
  await expect(menu).toHaveCount(0);
});

test("lifting a finger after a long press leaves the message menu open", async ({ page }) => {
  await page.goto("/dev/preview/ChatMessageActions?chrome=0");
  const message = page.getByText("The workshop opens at six.");
  await expect(message).toBeVisible();
  const box = (await message.boundingBox())!;
  const client = await page.context().newCDPSession(page);
  const point = { id: 1, x: box.x + box.width / 2, y: box.y + box.height / 2 };
  await client.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: [point] });
  const menu = page.getByRole("dialog", { name: "Message actions" });
  await expect(menu).toBeVisible();
  await client.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
  await expect(menu.getByRole("button", { name: "Reply" })).toBeVisible();
});
