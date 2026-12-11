import type { ChatMedia, Conversation, Message } from "#lib/types";

// Generated pictures only (original SVG, media-off safe): a gradient with a sun and hills.
function picture(w: number, h: number, a: string, b: string) {
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="${w}" height="${h}" viewBox="0 0 ${w} ${h}"><defs><linearGradient id="g" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="${a}"/><stop offset="1" stop-color="${b}"/></linearGradient></defs><rect width="100%" height="100%" fill="url(#g)"/><circle cx="${w * 0.72}" cy="${h * 0.3}" r="${Math.min(w, h) * 0.12}" fill="#fff8"/><path d="M0 ${h * 0.75} Q${w * 0.3} ${h * 0.55} ${w * 0.6} ${h * 0.75} T${w} ${h * 0.7} V${h} H0Z" fill="#0003"/></svg>`;
  return `data:image/svg+xml,${encodeURIComponent(svg)}`;
}
const item = (kind: "image" | "video", w: number, h: number, a: string, b: string, duration?: number): ChatMedia => {
  const url = picture(w, h, a, b);
  return { kind, width: w, height: h, duration, blur: url, local: { thumb: url, feed: url, full: url, poster: url } };
};
const chat: Conversation = { id: "preview-chat", personIds: ["lena"], title: "Lena", unread: 0, messages: [] };
const message = (media: ChatMedia[], extra: Partial<Message> = {}): Message => ({ id: `m-${media.length}-${extra.upload?.phase ?? ""}`, authorId: "lena", text: "", time: "14:05", media, ...extra });
const onOpen = (index: number) => document.dispatchEvent(new CustomEvent("preview-action", { detail: `open ${index}` }));
const landscape = item("image", 1600, 1200, "#ae5136", "#f2dfd2");
const strangerLandscape = (() => {
  const canvas = document.createElement("canvas");
  canvas.width = 160;
  canvas.height = 120;
  const context = canvas.getContext("2d");
  if (!context) return landscape;
  context.fillStyle = "#aecbe0";
  context.fillRect(0, 0, 160, 120);
  context.fillStyle = "#fff2ad";
  context.beginPath();
  context.arc(115, 36, 15, 0, Math.PI * 2);
  context.fill();
  context.fillStyle = "#577a55";
  context.beginPath();
  context.moveTo(0, 106);
  context.lineTo(45, 54);
  context.lineTo(95, 92);
  context.lineTo(160, 62);
  context.lineTo(160, 120);
  context.lineTo(0, 120);
  context.fill();
  const url = canvas.toDataURL();
  return { ...landscape, blur: url, local: { thumb: url, feed: url, full: url } };
})();
const portrait = item("image", 900, 1600, "#167b80", "#d0ece8");
const video = item("video", 1920, 1080, "#6b5ca5", "#eddbf4", 42);
const inline = { ...video, local: { ...video.local, full: new URL("../../../tests/fixtures/video/h264.mp4", import.meta.url).href } };
const six = [landscape, portrait, video, item("image", 1200, 1200, "#3f7d4e", "#d8ecd9"), item("image", 1400, 900, "#2f5d8a", "#d6e4f2"), item("image", 800, 1000, "#b4476e", "#f4d6e1")];
const loading: ChatMedia = { kind: "image", width: 1600, height: 1200, blur: picture(20, 15, "#ae5136", "#f2dfd2"), stored: { thumb: "missing-thumb", feed: "missing-feed", full: "missing-full" } };

// Media sync (docs/specs/media-sync.md): a profile-link chat with someone not met (nothing loads
// by itself), a photo whose server copy is gone (the demo's 410 fixture), the web-only line.
const linkChat: Conversation = { id: "preview-link", personIds: ["jonas"], title: "spokeandsteel.cc", unread: 0, messages: [], link: "received" };
const remote = (kind: "image" | "video", w: number, h: number, a: string, b: string, size: number, duration?: number): ChatMedia =>
  ({ kind, width: w, height: h, duration, size, blur: picture(20, Math.round((20 * h) / w), a, b) });
const sentDaysAgo = (days: number) => new Date(Date.now() - days * 86_400_000).toISOString();
const lena: Conversation = { ...chat, id: "lena" };

export default { chat, message: message([landscape]), onOpen };
export const variants = {
  stranger: { chat: linkChat, message: message([strangerLandscape], { id: "stranger-photo", authorId: "preview-stranger" }), onOpen },
  portrait: { chat, message: message([portrait]), onOpen },
  video: { chat, message: message([video]), onOpen },
  inlineVideo: { chat, message: message([inline]), onOpen },
  three: { chat, message: message(six.slice(0, 3)), onOpen },
  six: { chat, message: message(six), onOpen },
  loading: { chat, message: message([loading]), onOpen },
  uploading: { chat, message: message([landscape, portrait], { authorId: "me", upload: { phase: "uploading", done: 3, total: 8 } }), onOpen },
  tapToDownload: { chat: linkChat, message: message([remote("image", 1600, 1100, "#3b72a6", "#d6e4f2", 412_000), remote("video", 1280, 720, "#6b5ca5", "#eddbf4", 8_400_000, 14)]), onOpen },
  unavailable: { chat: lena, message: { ...message([remote("image", 1200, 900, "#3f7d4e", "#d8ecd9", 230_000)]), id: "media-demo-lena-old", sentAt: sentDaysAgo(32) }, onOpen },
  webOnly: { chat, message: message([landscape], { sentAt: sentDaysAgo(3) }), onOpen, native: false },
  failed: { chat, message: message([video], { authorId: "me", upload: { phase: "failed", done: 0, total: 0, error: "503" } }), onOpen, onRetry: () => onOpen(-1) },
};
