import { readFile } from "node:fs/promises";

// Marco, 29 Nov 2026: composer tiles, no global top bar in an open chat (phones), bars hide while
// scrolling back through the history, no hint, stickers.
const pause = (page, ms) => page.waitForTimeout(ms);

async function photo(page, name, from, to) {
  const data = await page.evaluate(({ from, to }) => {
    const canvas = Object.assign(document.createElement("canvas"), { width: 1200, height: 900 });
    const c = canvas.getContext("2d");
    const g = c.createLinearGradient(0, 0, 1200, 900);
    g.addColorStop(0, from);
    g.addColorStop(1, to);
    c.fillStyle = g;
    c.fillRect(0, 0, 1200, 900);
    return canvas.toDataURL("image/jpeg", 0.9).split(",")[1];
  }, { from, to });
  return { name, mimeType: "image/jpeg", buffer: Buffer.from(data, "base64") };
}

export default async function steps(page, { caption, checkpoint }) {
  await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
  const log = page.getByRole("log", { name: "Messages" });
  await log.waitFor();
  caption("An open chat: its own header at the top, no hint under the field");
  const field = page.getByRole("textbox", { name: "Message", exact: true });
  for (let i = 1; i <= 10; i++) {
    await field.fill(`Plans for the weekend, part ${i}`);
    await field.press("Enter");
  }
  await field.blur();
  await pause(page, 1200);
  await checkpoint?.("chat");
  const phone = (page.viewportSize()?.width ?? 0) < 900;
  if (phone) {
    caption("Scrolling back: the header and tab bar step aside, the field stays");
    const box = await log.boundingBox();
    await page.mouse.move(box.x + box.width / 2, box.y + box.height / 2);
    for (let i = 0; i < 8; i++) { await page.mouse.wheel(0, -120); await pause(page, 80); }
    await pause(page, 900);
    await checkpoint?.("scrolled");
    caption("They come back after a moment");
    await pause(page, 3200);
  }
  caption("Photos and a video: square tiles with progress, then thumbnails");
  await page.getByLabel("Choose an attachment").setInputFiles([
    await photo(page, "harbour.jpg", "#ae5136", "#f2dfd2"),
    await photo(page, "garden.jpg", "#167b80", "#d0ece8"),
    { name: "clip.mp4", mimeType: "video/mp4", buffer: await readFile(new URL("../../tests/fixtures/video/h264.mp4", import.meta.url)) },
  ]);
  const tiles = page.getByRole("list", { name: "Attachments" }).getByRole("listitem");
  await tiles.nth(2).locator(".tile-video").waitFor({ timeout: 60_000 });
  await pause(page, 1200);
  await checkpoint?.("tiles");
  caption("× removes one");
  await page.getByRole("button", { name: "Remove photo 2" }).click();
  await pause(page, 1000);
  await page.getByRole("button", { name: "Send", exact: true }).click();
  await log.locator(".cm-grid").last().waitFor({ timeout: 60_000 });
  await pause(page, 1200);
  caption("Stickers send again");
  await page.getByRole("button", { name: "Show emoji and stickers" }).click();
  await page.getByRole("tab", { name: /Stickers/ }).click();
  await pause(page, 600);
  await page.getByRole("button", { name: "Send sticker: Hi!" }).click();
  await log.getByRole("img", { name: "Sticker: Hi!" }).last().waitFor();
  await pause(page, 1400);
  await checkpoint?.("sticker");
}
