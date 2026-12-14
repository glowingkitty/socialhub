import { expect, test, type Page } from "@playwright/test";

// Marco, 14 Dec 2026: the long-press menu must never be cut off, and a long message shows a
// shortened, faded preview (at most ~40% of the visible height), never a hard slice.

const long = Array.from({ length: 60 }, (_, index) => `Line ${index + 1} of a very long message about the repair café.`).join(" ");

async function openChat(page: Page) {
  await page.goto("/#chats");
  await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
  return page.getByRole("log", { name: "Messages" });
}

async function sendLong(page: Page) {
  const field = page.getByRole("textbox", { name: "Message", exact: true });
  await field.fill(long);
  await page.getByRole("button", { name: "Send", exact: true }).click();
  const row = page.getByRole("log", { name: "Messages" }).locator(".chat-message-row").filter({ hasText: "Line 60 of a very long" }).last();
  await expect(row).toBeVisible();
  return row;
}

async function openMenu(page: Page, target: import("@playwright/test").Locator) {
  await target.click({ button: "right", position: { x: 20, y: 20 } });
  const menu = page.getByRole("dialog", { name: "Message actions" });
  await expect(menu).toBeVisible();
  return menu;
}

async function visibleBottom(page: Page) {
  return page.evaluate(() => {
    const nav = document.querySelector<HTMLElement>(".bottom-nav");
    const navTop = nav && nav.offsetParent !== null ? nav.getBoundingClientRect().top : Infinity;
    return Math.min(innerHeight, navTop > innerHeight / 2 ? navTop : Infinity);
  });
}

test("a very long message shows a faded preview and the whole menu inside the visible area", async ({ page }) => {
  await openChat(page);
  const row = await sendLong(page);
  const menu = await openMenu(page, row);
  const panel = menu.locator(".chat-message-menu");
  const preview = page.getByTestId("chat-menu-preview");
  const viewport = page.viewportSize()!;
  const bottom = await visibleBottom(page);
  const panelBox = (await panel.boundingBox())!;
  const previewBox = (await preview.boundingBox())!;
  expect(panelBox.y).toBeGreaterThanOrEqual(0);
  expect(panelBox.y + panelBox.height).toBeLessThanOrEqual(bottom + 0.5);
  expect(previewBox.y).toBeGreaterThanOrEqual(0);
  expect(previewBox.height).toBeLessThanOrEqual(viewport.height * 0.4 + 1);
  await expect(preview).toHaveAttribute("data-clipped", "");
  await expect(preview).toHaveCSS("mask-image", /linear-gradient/);
  // The preview and the menu don't overlap.
  const overlap = Math.min(panelBox.y + panelBox.height, previewBox.y + previewBox.height) - Math.max(panelBox.y, previewBox.y);
  expect(overlap).toBeLessThanOrEqual(0.5);
  // Every action is reachable and works, the last one included.
  const last = menu.getByRole("button", { name: "Select messages" });
  await last.scrollIntoViewIfNeeded();
  const lastBox = (await last.boundingBox())!;
  expect(lastBox.y + lastBox.height).toBeLessThanOrEqual(bottom + 0.5);
  await last.click();
  await expect(menu).toHaveCount(0);
  await expect(page.getByRole("checkbox", { name: "Select message" }).first()).toBeVisible();
});

test("a short message keeps its place and the menu is not clipped", async ({ page }) => {
  const log = await openChat(page);
  const row = log.locator('[data-message-id="m3"]');
  const before = (await row.locator(".message-row").boundingBox())!;
  const menu = await openMenu(page, row);
  const preview = page.getByTestId("chat-menu-preview");
  await expect(preview).not.toHaveAttribute("data-clipped", "");
  const previewBox = (await preview.boundingBox())!;
  const panel = (await menu.locator(".chat-message-menu").boundingBox())!;
  const bottom = await visibleBottom(page);
  expect(panel.y + panel.height).toBeLessThanOrEqual(bottom + 0.5);
  expect(previewBox.height).toBeCloseTo(before.height, 0);
  await expect(menu.locator(".chat-message-menu")).not.toHaveAttribute("data-fade-bottom", "");
});

test.describe("small phone", () => {
  test.use({ viewport: { width: 320, height: 568 } });

  test("on a small screen a menu taller than the room scrolls with a fade and every item works", async ({ page }) => {
    await openChat(page);
    const row = await sendLong(page);
    const menu = await openMenu(page, row);
    const panel = menu.locator(".chat-message-menu");
    const bottom = await visibleBottom(page);
    const box = (await panel.boundingBox())!;
    expect(box.y).toBeGreaterThanOrEqual(0);
    expect(box.y + box.height).toBeLessThanOrEqual(bottom + 0.5);
    const scrolls = await panel.evaluate((node) => node.scrollHeight > node.clientHeight + 1);
    if (scrolls) {
      await expect(panel).toHaveAttribute("data-fade-bottom", "");
      await panel.evaluate((node) => { node.scrollTop = node.scrollHeight; node.dispatchEvent(new Event("scroll")); });
      await expect(panel).not.toHaveAttribute("data-fade-bottom", "");
      await expect(panel).toHaveAttribute("data-fade-top", "");
    }
    await page.screenshot({ path: test.info().outputPath("small-phone-long-message-menu.png") });
    await menu.getByRole("button", { name: "Copy" }).click();
    await expect(menu).toHaveCount(0);
  });
});
