import { expect, test } from "@playwright/test";

test("a group bubble keeps the sender, safe inline URL and edit time visible", async ({ page }) => {
  await page.goto("/dev/preview/MessageBubble?chrome=0&variant=edited");
  const bubble = page.locator(".message-row[data-component=MessageBubble]");
  await expect(bubble.locator(".message-author-avatar")).toBeVisible();
  await expect(bubble.locator("strong")).toHaveText("Lena");
  const link = bubble.getByRole("link", { name: "https://example.com/repair-guide" });
  await expect(link).toHaveAttribute("href", "https://example.com/repair-guide");
  await expect(link).toHaveAttribute("rel", "noopener noreferrer");
  await expect(bubble.locator("p")).toHaveText("Bring the checklist (https://example.com/repair-guide).");
  const time = bubble.locator("time");
  await expect(time).toHaveText(/ · Edited$/);
  await expect(time).toHaveAttribute("datetime", "2026-10-23T09:30:00Z");
  await expect(time).toHaveAttribute("title", /9:38/);
});

test("the full-screen composer shows the real retention and makes each selected photo accessible", async ({ page }) => {
  await page.goto("/dev/preview/ChatMediaComposer?chrome=0");
  const composer = page.getByRole("dialog", { name: "Send to Friday Makers" });
  await expect(composer.getByText("Kept in the chat", { exact: true })).toBeVisible();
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
  // Draw opens the shared photo editor on its drawing tab (9884f173).
  await composer.getByRole("button", { name: "Draw", exact: true }).click();
  const editor = page.getByRole("dialog", { name: "Edit photo" });
  await expect(editor.getByRole("button", { name: "Undo drawing" })).toBeDisabled();
  await page.keyboard.press("Escape");
  await expect(editor).toHaveCount(0);
  await composer.getByRole("button", { name: "Media timer" }).click();
  await composer.getByRole("button", { name: "View once" }).click();
  await expect(composer.getByText(/still take screenshots/)).toBeVisible();
  await expect(composer.getByRole("textbox", { name: "Caption" })).toBeVisible();
  await composer.getByRole("button", { name: "Remove attachment 2" }).click();
  await expect(composer.getByRole("button", { name: "Preview attachment 2" })).toHaveCount(0);
});

const listenFor = (page: import("@playwright/test").Page, event: string) => page.evaluate((event) => {
  (window as any).__events = [];
  window.addEventListener(event, (e) => (window as any).__events.push((e as CustomEvent).detail));
}, event);
const heard = (page: import("@playwright/test").Page) => page.evaluate(() => (window as any).__events as string[]);

test("the post options button closes the blurred menu on a second click", async ({ page }) => {
  await page.goto("/dev/preview/PostCard?chrome=0");
  const button = page.getByRole("button", { name: "Post options", exact: true });
  await expect(button).toBeVisible();
  const box = (await button.boundingBox())!;
  await button.click();
  const dialog = page.getByRole("dialog", { name: "Post options" });
  await expect(dialog.getByRole("menu", { name: "Post options" })).toBeVisible();
  await expect(dialog).toHaveCSS("backdrop-filter", /blur/);
  await page.mouse.click(box.x + box.width / 2, box.y + box.height / 2);
  await expect(dialog).toHaveCount(0);
  await expect(button).toHaveAttribute("aria-expanded", "false");
});

test("message actions open by right click with reactions and one icon per action", async ({ page }) => {
  await page.goto("/dev/preview/ChatMessageActions?chrome=0");
  const message = page.getByText("The workshop opens at six.");
  await expect(message).toBeVisible();
  const original = page.locator(".chat-message-row .bubble");
  const originalPosition = await original.boundingBox();
  await message.click({ button: "right" });
  const menu = page.getByRole("dialog", { name: "Message actions" });
  await expect(menu).toBeVisible();
  // The original stays in its row; a lifted, non-interactive copy shows above the blur.
  await expect(page.locator(".chat-message-row[data-menu-open] .bubble")).toHaveText(/The workshop opens at six/);
  const preview = page.getByTestId("chat-menu-preview");
  await expect(preview.getByText("The workshop opens at six.")).toHaveCount(1);
  await expect(preview).toHaveAttribute("aria-hidden", "true");
  // The copy moves only as far as needed for the whole menu to fit beside it.
  const lifted = (await preview.locator(".bubble").boundingBox())!;
  expect(Math.abs(lifted.y - originalPosition!.y)).toBeLessThan(80);
  expect(await original.boundingBox()).toEqual(originalPosition);
  const reactions = menu.getByRole("group", { name: "React" });
  const actions = menu.getByRole("group", { name: "Actions" }).getByRole("button");
  await expect(actions).toHaveText(["Reply", "Copy", "Edit", "Pin", "Forward", "Delete", "Select text", "Select messages"]);
  const bar = (await reactions.boundingBox())!;
  const bubble = lifted;
  const boxes = await actions.evaluateAll((items) => items.map((item) => item.getBoundingClientRect().toJSON()));
  const menuBox = (await menu.locator(".chat-message-menu").boundingBox())!;
  expect(menuBox.y >= bubble.y + bubble.height - 1 || menuBox.y + menuBox.height <= bubble.y + 1).toBe(true);
  expect(boxes[0].y).toBeGreaterThanOrEqual(bar.y + bar.height - 1);
  expect(menuBox.y + menuBox.height).toBeLessThanOrEqual(page.viewportSize()!.height);
  for (let index = 1; index < boxes.length; index++) {
    expect(boxes[index].y).toBeGreaterThanOrEqual(boxes[index - 1].y + boxes[index - 1].height - 1);
    expect(Math.abs(boxes[index].x - boxes[0].x)).toBeLessThan(1);
  }
  for (const name of ["reply", "copy", "edit", "pin", "forward", "delete", "select-text", "select"]) {
    const row = menu.locator(`[data-action="${name}"]`);
    await expect(row.locator(`svg[data-action-icon="${name}"]`)).toBeVisible();
    await expect(row.locator("svg path").first()).toHaveAttribute("d", /.+/);
  }
  // A tap outside the menu closes it.
  await page.mouse.click(5, 5);
  await expect(menu).toHaveCount(0);
});

test("the full emoji catalogue is searchable from the message menu", async ({ page }) => {
  await page.goto("/dev/preview/ChatMessageActions?chrome=0");
  await listenFor(page, "chat-preview-reaction");
  await page.getByText("The workshop opens at six.").click({ button: "right" });
  const menu = page.getByRole("dialog", { name: "Message actions" });
  await menu.getByRole("button", { name: "Choose another emoji" }).click();
  await menu.getByRole("textbox", { name: "Search emoji" }).fill("turtle");
  await menu.getByRole("button", { name: "turtle" }).click();
  await expect(menu).toHaveCount(0);
  expect(await heard(page)).toEqual(["🐢"]);
});

test("the keyboard opens the message menu from the focused message", async ({ page }) => {
  await page.goto("/dev/preview/ChatMessageActions?chrome=0");
  const row = page.locator(".chat-message-row");
  await row.focus();
  await page.keyboard.press("Shift+F10");
  const menu = page.getByRole("dialog", { name: "Message actions" });
  await expect(menu).toBeVisible();
  await expect(menu.getByRole("button", { name: "Heart" })).toBeFocused();
  await page.keyboard.press("Escape");
  await expect(menu).toHaveCount(0);
  await row.focus();
  await page.keyboard.press("Enter");
  await expect(menu).toBeVisible();
});

test("my reaction is marked in the menu and my chip removes it in one tap; other chips list people", async ({ page }) => {
  await page.goto("/dev/preview/ChatMessageActions?chrome=0&variant=reacted");
  await listenFor(page, "chat-preview-reaction");
  await page.getByRole("button", { name: "Remove your ❤️ reaction (1)" }).click();
  await expect(page.getByRole("dialog")).toHaveCount(0);
  expect(await heard(page)).toEqual(["❤️"]);
  await page.getByText("The workshop opens at six.").click({ button: "right" });
  const menu = page.getByRole("dialog", { name: "Message actions" });
  await expect(menu.getByRole("button", { name: "Heart" })).toHaveAttribute("aria-pressed", "true");
  await expect(menu.getByRole("button", { name: "Thumbs up" })).toHaveAttribute("aria-pressed", "false");
  await menu.getByRole("button", { name: "Thumbs up" }).click();
  await expect(menu).toHaveCount(0);
  expect(await heard(page)).toEqual(["❤️", "👍"]);
  await listenFor(page, "chat-preview-dialog");
  await page.getByRole("button", { name: "👍 1 reactions" }).click();
  expect(await heard(page)).toEqual(["reaction:👍"]);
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
  const actionRows = menu.getByRole("group", { name: "Actions" }).getByRole("button");
  await expect(actionRows).toHaveCount(8);
  await expect(menu.locator(".chat-action-backdrop")).toHaveCSS("backdrop-filter", /blur/);
  for (const row of await actionRows.all()) await expect(row.locator("svg[data-action-icon]")).toBeVisible();
  // Tapping outside closes it.
  await client.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: [{ id: 2, x: 4, y: 4 }] });
  await client.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
  await expect(menu).toHaveCount(0);
  await client.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: [point] });
  await expect(menu).toBeVisible();
  await client.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
  const panel = (await menu.locator(".chat-message-menu").boundingBox())!;
  const swipe = { id: 3, x: panel.x + panel.width / 2, y: panel.y + 14 };
  await client.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: [swipe] });
  await client.send("Input.dispatchTouchEvent", { type: "touchMove", touchPoints: [{ ...swipe, y: swipe.y + 74 }] });
  await client.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
  await expect(menu).toHaveCount(0);
});
