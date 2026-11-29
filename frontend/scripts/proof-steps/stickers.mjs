// Proof steps for own sticker packs and the Telegram import (docs/specs/stickers.md), used by
// proof-capture.mjs: make a pack from a cut-out, a photo and a GIF; import a Telegram pack
// (a mocked helper serving the synthetic fixtures; never real third-party stickers) in all three
// formats with one failed item; send static, animated and video stickers in a chat.
import { readFile } from "node:fs/promises";

const pause = (page, ms) => page.waitForTimeout(ms);
const fixture = (name) => new URL(`../../tests/fixtures/stickers/${name}`, import.meta.url);
const FILES = {
  STATIC_FILE_01: "static.webp", STATIC_THUMB_01: "static-thumb.webp",
  ANIMATED_FILE_1: "animated.tgs", ANIMATED_THUMB1: "animated-thumb.webp",
  VIDEO_FILE_0001: "video.webm", VIDEO_THUMB_001: "video-thumb.webp",
};
const item = (id, format, emoji, thumb) => ({ file_id: id, ticket: `t-${id}`, format, emoji, width: 512, height: 512, ...(thumb ? { thumbnail: { file_id: thumb, ticket: `t-${thumb}` } } : {}) });

async function mockTelegram(page) {
  await page.route("**/__demo/telegram/**", async (route) => {
    const url = new URL(route.request().url());
    if (url.pathname.includes("/sets/"))
      return route.fulfill({ status: 200, contentType: "application/json", body: JSON.stringify({
        name: "fixture_pack", title: "Fixture pack", sticker_type: "regular", link: "https://t.me/addstickers/fixture_pack", total: 4, truncated: false,
        stickers: [item("STATIC_FILE_01", "webp", "😀", "STATIC_THUMB_01"), item("ANIMATED_FILE_1", "tgs", "🎉", "ANIMATED_THUMB1"), item("VIDEO_FILE_0001", "webm", "🐝", "VIDEO_THUMB_001"), item("EVIL_FILE_00001", "webp", "😈")],
      }) });
    const name = FILES[url.pathname.split("/").pop()];
    if (!name) return route.fulfill({ status: 422, contentType: "application/json", body: '{"detail":"not_a_sticker_file"}' });
    return route.fulfill({ status: 200, contentType: "application/octet-stream", body: await readFile(fixture(name)) });
  });
}

export default async function steps(page, { caption, checkpoint }) {
  await mockTelegram(page);
  await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
  await page.getByRole("log", { name: "Messages" }).waitFor();
  await page.getByRole("button", { name: "Show emoji and stickers" }).click();
  await page.getByRole("tab", { name: /Stickers/ }).click();
  caption("Stickers: built-in packs, then your own; ⚙︎ manages packs");
  await pause(page, 1200);
  await page.getByRole("button", { name: "Manage sticker packs" }).click();
  const dialog = page.getByRole("dialog");
  await dialog.getByRole("button", { name: "New pack" }).click();
  await dialog.getByLabel("Pack name").pressSequentially("Garden cut-outs", { delay: 40 });
  await dialog.getByRole("button", { name: "Create pack" }).click();
  caption("Own pack from a cut-out, a photo and a GIF: made square at 512 px on this device");
  await dialog.getByLabel("Choose images for stickers").setInputFiles([fixture("cutout.png"), fixture("photo.jpg"), fixture("animated.gif")].map((u) => u.pathname));
  await dialog.getByRole("status").filter({ hasText: "3 of 3 added." }).waitFor();
  await pause(page, 1500);
  await checkpoint?.("own-pack");
  await dialog.getByRole("button", { name: "Back to sticker packs" }).click();
  await dialog.getByRole("button", { name: "Import from Telegram" }).click();
  caption("Import from Telegram: paste the pack link (mocked Telegram, synthetic test stickers)");
  await dialog.getByLabel("Telegram pack link").pressSequentially("t.me/addstickers/fixture_pack", { delay: 30 });
  await dialog.getByRole("button", { name: "Find pack" }).click();
  await dialog.getByRole("button", { name: "Add to my stickers" }).click();
  await dialog.getByRole("status").filter({ hasText: "3 of 4 imported, 1 failed." }).waitFor();
  caption("Progress, the item that failed and why; static, animated (Lottie) and video stickers");
  await pause(page, 1800);
  await checkpoint?.("import");
  await dialog.getByRole("button", { name: "Open pack" }).click();
  await dialog.getByLabel(/Send this pack’s link with its stickers/).check();
  caption("Attribution and the opt-in to share the pack's link");
  await pause(page, 1800);
  await checkpoint?.("pack-info");
  await dialog.getByRole("button", { name: "Show in picker" }).click();
  caption("Send them: each sticker's artwork travels end-to-end encrypted with the message");
  for (const emoji of ["😀", "🎉", "🐝"]) {
    await page.getByRole("button", { name: `Send sticker: ${emoji} from Fixture pack` }).click();
    await pause(page, 900);
  }
  await page.getByRole("button", { name: "Show keyboard" }).click().catch(() => {});
  caption("Animated stickers loop in the chat; they pause off screen and stand still with reduced motion");
  await pause(page, 2500);
  await checkpoint?.("chat");
}
