// A local stand-in for Telegram's Bot API for the real-backend suite (scripts/e2b/web-stack.sh):
// getStickerSet, getFile and file downloads for one pack in all three formats, served from the
// synthetic fixtures (scripts/stickers/make-fixtures.sh). Never real third-party stickers.
// Usage: node frontend/tests/real/telegram-bot-mock.mjs <port> <token>
import { createServer } from "node:http";
import { readFile } from "node:fs/promises";

const [port = "8019", token = "123456:TEST-token"] = process.argv.slice(2);
const dir = new URL("../fixtures/stickers/", import.meta.url);
const sticker = (file_id, extra) => ({ file_id, file_unique_id: file_id, type: "regular", width: 512, height: 512, is_animated: false, is_video: false, ...extra });
const SET = {
  name: "fixture_pack", title: "Fixture pack", sticker_type: "regular",
  stickers: [
    sticker("STATIC_FILE_01", { emoji: "😀", thumbnail: { file_id: "STATIC_THUMB_01" } }),
    sticker("ANIMATED_FILE_1", { emoji: "🎉", is_animated: true, thumbnail: { file_id: "ANIMATED_THUMB1" } }),
    sticker("VIDEO_FILE_0001", { emoji: "🐝", is_video: true, thumbnail: { file_id: "VIDEO_THUMB_001" } }),
  ],
};
const PATHS = {
  STATIC_FILE_01: "stickers/a.webp", STATIC_THUMB_01: "thumbnails/a.webp",
  ANIMATED_FILE_1: "stickers/b.tgs", ANIMATED_THUMB1: "thumbnails/b.webp",
  VIDEO_FILE_0001: "stickers/c.webm", VIDEO_THUMB_001: "thumbnails/c.webp",
};
const FILES = {
  "stickers/a.webp": "static.webp", "thumbnails/a.webp": "static-thumb.webp",
  "stickers/b.tgs": "animated.tgs", "thumbnails/b.webp": "animated-thumb.webp",
  "stickers/c.webm": "video.webm", "thumbnails/c.webp": "video-thumb.webp",
};
const json = (res, status, body) => res.writeHead(status, { "content-type": "application/json" }).end(JSON.stringify(body));
createServer(async (req, res) => {
  const url = new URL(req.url, "http://localhost");
  if (url.pathname === `/bot${token}/getStickerSet`)
    return url.searchParams.get("name") === SET.name
      ? json(res, 200, { ok: true, result: SET })
      : json(res, 400, { ok: false, error_code: 400, description: "Bad Request: STICKERSET_INVALID" });
  if (url.pathname === `/bot${token}/getFile`) {
    const id = url.searchParams.get("file_id");
    return PATHS[id] ? json(res, 200, { ok: true, result: { file_id: id, file_size: 1000, file_path: PATHS[id] } }) : json(res, 400, { ok: false, description: "Bad Request: invalid file_id" });
  }
  const file = url.pathname.startsWith(`/file/bot${token}/`) && FILES[url.pathname.slice(`/file/bot${token}/`.length)];
  if (file) return res.writeHead(200, { "content-type": "application/octet-stream" }).end(await readFile(new URL(file, dir)));
  json(res, 404, { ok: false, description: "Not Found" });
}).listen(Number(port), "127.0.0.1");
