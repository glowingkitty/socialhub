import type { Page } from "@playwright/test";
import type { Message } from "../../src/lib/types";

/** A repeatable, browser-local conversation. Every 40 messages include all five rich row types. */
export async function seedLongChat(page: Page) {
  await page.goto("/#chats");
  await page.evaluate(async () => {
    const { demo } = await import("/src/lib/demo.ts" as string) as typeof import("../../src/lib/demo");
    const { samplePdf } = await import("/src/lib/components/ChatPdfViewer.preview.ts" as string);
    const { postAudioWav } = await import("/src/lib/post-audio.ts" as string);
    const { waveformOf } = await import("/src/lib/chat-files.ts" as string);
    const canvas = Object.assign(document.createElement("canvas"), { width: 96, height: 64 });
    const ctx = canvas.getContext("2d")!;
    ctx.fillStyle = "#36817a";
    ctx.fillRect(0, 0, canvas.width, canvas.height);
    const image = canvas.toDataURL();
    const pcm = Float32Array.from({ length: 16_000 }, (_, i) => 0.1 * Math.sin(i / 12));
    const { file, duration } = postAudioWav(pcm);
    const audio = URL.createObjectURL(file);
    const waveform = waveformOf(pcm);
    const pdf = URL.createObjectURL(new Blob([samplePdf()], { type: "application/pdf" }));
    const chat = demo.conversations.find(chat => chat.id === "christopher")!;
    chat.unread = 0;
    chat.messages = Array.from({ length: 10_000 }, (_, index): Message => {
      const row = {
        id: `long-${index}`, sequence: index + 1, authorId: index % 2 ? "christopher" : "me",
        text: `Workshop note ${index + 1}: meet at the front entrance.`, time: "09:30",
        sentAt: new Date(Date.UTC(2026, 0, 1, 0, index)).toISOString(),
      };
      switch (index % 40) {
        case 0: return { ...row, text: "", media: [{ kind: "image", width: 96, height: 64,
          local: { thumb: image, feed: image, full: image } }] };
        case 1: return { ...row, text: "", media: [{ kind: "audio", width: 0, height: 0, duration,
          waveform, mime: "audio/wav", local: { full: audio } }] };
        case 2: return { ...row, text: "", media: [{ kind: "file", width: 0, height: 0, pages: 2,
          filename: "Workshop plan.pdf", mime: "application/pdf", local: { full: pdf, thumb: image } }] };
        case 3: return { ...row, text: "https://example.test/workshop",
          linkPreview: { title: "Workshop", description: "Synthetic preview", thumbnail: image } };
        case 4: return { ...row, text: "", call: { media: "audio", outcome: "completed", seconds: 45, outgoing: true } };
        default: return row;
      }
    });
  });
}
