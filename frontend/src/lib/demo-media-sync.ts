/**
 * Media-sync fixtures for the demo (fixtures build, `?media-demo`; see `media-sync.ts`
 * `mediaDemo`). Every picture here is drawn by this code on a canvas (gradients and shapes, no
 * external or licensed media; docs/reports/media-inventory.md), so they also work in media-off
 * mode.
 *
 * - Lena: a photo from 3 days ago (served by the stand-in "server" below, then kept in the
 *   browser's media store) and one from 32 days ago whose server copy is gone ("Open on your
 *   phone", or "Requested · waiting for your other device" with `?media-demo=native`).
 * - Christopher and Friday Makers: photos already kept in this browser (the Storage screen).
 * - A profile-link chat with someone you haven't met (spokeandsteel.cc): a photo, a video and a
 *   voice message that never load by themselves (blurred, "Tap to download").
 */
import { demo, saveDemo } from "./demo";
import { putMedia, type StoredPart } from "./media-store";
import type { ChatMedia, Conversation, Message } from "./types";

const DAY = 86_400_000;
export const MEDIA_DEMO_LINK_CHAT = "media-demo-link";

interface Picture { seed: number; width: number; height: number }
interface Seed {
  chat: string;
  id: string;
  authorId: string;
  text: string;
  daysAgo: number;
  pictures: Picture[];
  video?: boolean;
  voice?: boolean;
  /** The server copy is gone (older than 30 days). */
  gone?: boolean;
  /** Already kept in this browser when the demo starts. */
  kept?: boolean;
}

const SEEDS: Seed[] = [
  { chat: "lena", id: "media-demo-lena-old", authorId: "lena", text: "From the summer picnic", daysAgo: 32, pictures: [{ seed: 3, width: 1200, height: 900 }], gone: true },
  { chat: "lena", id: "media-demo-lena-recent", authorId: "lena", text: "The colours from Sunday", daysAgo: 3, pictures: [{ seed: 7, width: 1200, height: 1500 }] },
  { chat: "christopher", id: "media-demo-chris", authorId: "christopher", text: "The lamp, finished!", daysAgo: 9, kept: true,
    pictures: [{ seed: 11, width: 1600, height: 1200 }, { seed: 12, width: 1200, height: 1600 }, { seed: 13, width: 1400, height: 1400 }] },
  { chat: "makers", id: "media-demo-makers", authorId: "ellie", text: "Before and after the repair", daysAgo: 12, kept: true,
    pictures: [{ seed: 21, width: 1600, height: 1000 }, { seed: 22, width: 1600, height: 1000 }] },
  { chat: MEDIA_DEMO_LINK_CHAT, id: "media-demo-link-media", authorId: "jonas", text: "Here’s our route and a short clip from last week’s ride.", daysAgo: 1,
    pictures: [{ seed: 31, width: 1600, height: 1100 }], video: true },
  { chat: MEDIA_DEMO_LINK_CHAT, id: "media-demo-link-voice", authorId: "jonas", text: "", daysAgo: 1, pictures: [], voice: true },
];

const HUES = [18, 176, 280, 130, 330, 40, 210, 160];
/** A generated picture: soft gradient, a sun and rolling hills, in the seed's colours. */
function draw(canvas: HTMLCanvasElement, { seed, width, height }: Picture) {
  canvas.width = width;
  canvas.height = height;
  const g = canvas.getContext("2d")!;
  const hue = HUES[seed % HUES.length];
  const sky = g.createLinearGradient(0, 0, 0, height);
  sky.addColorStop(0, `hsl(${hue} 60% 78%)`);
  sky.addColorStop(1, `hsl(${(hue + 40) % 360} 55% 58%)`);
  g.fillStyle = sky;
  g.fillRect(0, 0, width, height);
  g.fillStyle = `hsl(${(hue + 180) % 360} 80% 88%)`;
  g.beginPath();
  g.arc(width * (0.25 + (seed % 5) * 0.12), height * 0.3, Math.min(width, height) * 0.12, 0, Math.PI * 2);
  g.fill();
  for (let layer = 0; layer < 3; layer++) {
    g.fillStyle = `hsl(${(hue + 200 + layer * 15) % 360} ${40 + layer * 10}% ${42 - layer * 9}%)`;
    g.beginPath();
    g.moveTo(0, height);
    for (let x = 0; x <= width; x += width / 24) {
      g.lineTo(x, height * (0.55 + layer * 0.12) + Math.sin(x / width * Math.PI * (2 + layer) + seed) * height * 0.06);
    }
    g.lineTo(width, height);
    g.fill();
  }
}

function picture(p: Picture, longest: number, type = "image/jpeg"): Promise<Blob> {
  const scale = Math.min(1, longest / Math.max(p.width, p.height));
  const canvas = document.createElement("canvas");
  draw(canvas, { ...p, width: Math.round(p.width * scale), height: Math.round(p.height * scale) });
  return new Promise((resolve, reject) => canvas.toBlob((blob) => (blob ? resolve(blob) : reject(new Error("canvas_failed"))), type, 0.92));
}
function blurOf(p: Picture): string {
  const canvas = document.createElement("canvas");
  const scale = 20 / Math.max(p.width, p.height);
  draw(canvas, { ...p, width: Math.max(1, Math.round(p.width * scale)), height: Math.max(1, Math.round(p.height * scale)) });
  return canvas.toDataURL("image/jpeg", 0.6);
}
const VIDEO_PICTURE: Picture = { seed: 5, width: 1280, height: 720 };

/** A two-second 440 Hz tone (WAV): the demo voice message. */
function tone(): Blob {
  const rate = 8000;
  const samples = rate * 2;
  const buffer = new ArrayBuffer(44 + samples * 2);
  const view = new DataView(buffer);
  const text = (offset: number, value: string) => [...value].forEach((c, i) => view.setUint8(offset + i, c.charCodeAt(0)));
  text(0, "RIFF"); view.setUint32(4, 36 + samples * 2, true); text(8, "WAVE"); text(12, "fmt ");
  view.setUint32(16, 16, true); view.setUint16(20, 1, true); view.setUint16(22, 1, true);
  view.setUint32(24, rate, true); view.setUint32(28, rate * 2, true); view.setUint16(32, 2, true); view.setUint16(34, 16, true);
  text(36, "data"); view.setUint32(40, samples * 2, true);
  for (let i = 0; i < samples; i++) view.setInt16(44 + i * 2, Math.sin((i / rate) * Math.PI * 2 * 440) * 6000 * Math.min(1, (samples - i) / 800), true);
  return new Blob([buffer], { type: "audio/wav" });
}

function media(seed: Seed): ChatMedia[] {
  const out: ChatMedia[] = seed.pictures.map((p, i) => ({
    kind: "image", width: p.width, height: p.height, blur: blurOf(p), filename: `${seed.id}-${i + 1}.jpg`, mime: "image/jpeg", size: 180_000 + p.seed * 9_000,
  }));
  if (seed.video) out.push({ kind: "video", width: VIDEO_PICTURE.width, height: VIDEO_PICTURE.height, duration: 14, blur: blurOf(VIDEO_PICTURE), filename: "ride.mp4", mime: "video/mp4", size: 8_400_000 });
  if (seed.voice) out.push({ kind: "audio", width: 1, height: 1, duration: 2, mime: "audio/wav", size: 32_044, filename: "voice.wav",
    waveform: Array.from({ length: 64 }, (_, i) => 60 + Math.round(Math.abs(Math.sin(i / 3)) * 160)) });
  return out;
}

function message(seed: Seed, now: number): Message {
  const sent = new Date(now - seed.daysAgo * DAY);
  return {
    id: seed.id, authorId: seed.authorId, text: seed.text, sentAt: sent.toISOString(),
    time: sent.toLocaleDateString("en-GB", { day: "numeric", month: "short" }), media: media(seed),
  };
}

let seeding: Promise<void> | null = null;
/**
 * Add the fixture messages (once; again after a demo reset) and keep the "already kept" photos in
 * the media store. Synchronous for the messages, so the first render already has them.
 */
export function ensureMediaDemo(): Promise<void> {
  if (typeof document === "undefined") return Promise.resolve();
  const now = Date.now();
  const added: Seed[] = [];
  if (!demo.conversations.some((chat) => chat.id === MEDIA_DEMO_LINK_CHAT) && demo.people.some((p) => p.id === "jonas")) {
    const person = demo.people.find((p) => p.id === "jonas")!;
    const chat: Conversation = {
      id: MEDIA_DEMO_LINK_CHAT, personIds: ["jonas"], title: person.name, unread: 1, link: "received",
      messages: [{ id: "media-demo-link-hello", authorId: "jonas", text: "Hi! I found your profile link at the repair café.", time: "Yesterday",
        sentAt: new Date(now - DAY).toISOString() }],
    };
    demo.conversations.push(chat);
  }
  for (const seed of SEEDS) {
    const chat = demo.conversations.find((c) => c.id === seed.chat);
    if (!chat || chat.messages.some((m) => m.id === seed.id)) continue;
    const position = seed.chat === MEDIA_DEMO_LINK_CHAT ? chat.messages.length : chat.messages.findIndex((m) => !m.id.startsWith("media-demo-"));
    chat.messages.splice(position < 0 ? chat.messages.length : position, 0, message(seed, now));
    added.push(seed);
  }
  if (!added.length) return seeding ?? Promise.resolve();
  saveDemo();
  seeding = (async () => {
    for (const seed of added.filter((s) => s.kept)) {
      const at = now - seed.daysAgo * DAY;
      for (const [index, p] of seed.pictures.entries()) {
        for (const [part, longest] of [["thumb", 480], ["feed", 1280], ["full", 2560]] as [StoredPart, number][]) {
          await putMedia({ chat: seed.chat, message: seed.id, index, part, at, filename: `${seed.id}-${index + 1}.jpg` }, await picture(p, longest));
        }
      }
    }
  })().catch(() => {});
  return seeding;
}

/**
 * The demo's stand-in for the server (`chats.media`): the generated sizes of fixture items, `410`
 * for items whose server copy is gone, and nothing for anything else.
 */
export async function demoMediaFetch(chat: string, message: string, index: number, part: string): Promise<Blob> {
  const seed = SEEDS.find((s) => s.id === message && s.chat === chat);
  if (!seed) throw new Error("media_not_found");
  if (seed.gone) throw new Error("410: expired");
  // A short wait like a download, so the loading state shows.
  await new Promise((resolve) => setTimeout(resolve, 250));
  const longest = part === "thumb" ? 480 : part === "full" ? 2560 : 1280;
  if (index < seed.pictures.length) return picture(seed.pictures[index], longest);
  if (seed.voice) return tone();
  // The demo video: its poster only (videos stream on tap; the demo has no generated clip).
  if (part === "full") throw new Error("media_not_found");
  return picture(VIDEO_PICTURE, longest);
}
export const isMediaDemoMessage = (id: string) => id.startsWith("media-demo-");
