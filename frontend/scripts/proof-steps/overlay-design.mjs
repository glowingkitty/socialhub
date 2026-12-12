import { expect } from "@playwright/test";

export default async function overlayDesign(page, { caption, checkpoint, device }) {
  const people = page.getByRole("button", { name: "Add contact", exact: true });
  await expect(people).toBeVisible();
  caption("The People plus button opens Add contact directly.");
  await people.click();
  const sheet = page.getByRole("dialog", { name: "Add contact", exact: true });
  await expect(sheet).toBeVisible();
  await expect.poll(() => sheet.evaluate((node) => getComputedStyle(node, "::backdrop").backdropFilter)).toContain("blur(");
  await expect.poll(() => sheet.evaluate((node) => Math.abs(node.getBoundingClientRect().bottom - innerHeight))).toBeLessThan(1);
  await expect(sheet.locator(".camera-area")).not.toHaveAttribute("data-camera", "starting");
  await expect(sheet.getByRole("link", { name: "Import instead" })).toBeInViewport();
  await expect(page.getByRole("menu")).toHaveCount(0);
  await checkpoint("people-add-contact-sheet");

  caption("Import instead opens the import options inside the same sheet.");
  await sheet.getByRole("link", { name: "Import instead" }).click();
  await expect(sheet.getByRole("heading", { name: "Add your people" })).toBeVisible();
  await checkpoint("import-in-add-contact");
  await sheet.getByRole("button", { name: "Close", exact: true }).click();
  await sheet.getByRole("button", { name: "Back to people" }).click();

  caption("Open a chat and reveal a message's options.");
  await page.getByRole("navigation", { name: "Main navigation" }).getByRole("link", { name: "Chats", exact: true }).click();
  await page.locator('.chat-item[aria-label*="Christopher"]').click();
  const row = page.locator('[data-message-id="m3"]');
  await row.scrollIntoViewIfNeeded();
  if (device === "phone") {
    const bubble = await row.locator(".bubble").boundingBox();
    const client = await page.context().newCDPSession(page);
    await client.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: [{
      id: 1, x: bubble.x + bubble.width / 2, y: bubble.y + bubble.height / 2,
    }] });
    await expect(page.getByRole("dialog", { name: "Message actions" })).toBeVisible();
    await client.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
  } else {
    await row.locator(".bubble").click({ button: "right" });
  }
  const menu = page.getByRole("dialog", { name: "Message actions" });
  await expect(menu.locator(".chat-action-backdrop")).toHaveCSS("backdrop-filter", /blur/);
  await expect(menu.locator(".chat-action-backdrop")).toHaveCSS("clip-path", /path/);
  const rows = menu.getByRole("group", { name: "Actions" }).getByRole("button");
  await expect(rows.first()).toBeVisible();
  for (const action of await rows.all()) await expect(action.locator("svg[data-action-icon]")).toBeVisible();
  caption("Each message action has a glyph, and the rest of the app blurs.");
  await checkpoint("message-actions");
}
