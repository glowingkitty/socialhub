import { execFileSync } from "node:child_process";
import { expect } from "@playwright/test";
import { samplePdf } from "../../src/lib/components/ChatPdfViewer.preview.ts";

/** A repeatable, browser-local conversation. Every 40 messages include all five rich row types. */
export async function seedLongChat(page, withTargets = false, base = "", beforeReload, unreadFrom, length = 10_000) {
  await page.goto(`${base}/#chats`);
  // Populate the demo's ordinary saved record through its own send action. A reload will now
  // hydrate the same long conversation in both the Vite test server and the production bundle.
  await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
  const field = page.getByRole("textbox", { name: "Message", exact: true });
  await field.fill("Prepare cached conversation");
  await field.press("Enter");
  await page.getByRole("log").getByText("Prepare cached conversation", { exact: true }).waitFor();
  const voice = execFileSync("ffmpeg", ["-v", "error", "-f", "lavfi", "-i", "flite=text=On my way:voice=slt",
    "-ar", "16000", "-ac", "1", "-f", "wav", "pipe:1"]);
  await page.route("**/__chat_fixture__/voice.wav", route => route.fulfill({ contentType: "audio/wav", body: voice }));
  await page.route("**/__chat_fixture__/plan.pdf", route => route.fulfill({ contentType: "application/pdf", body: samplePdf() }));
  await beforeReload?.(page);
  await page.goto(`${base}/#chats`);
  // The demo state is sealed at rest (lib/secure-store.ts privatePrefs). Read the saved record
  // through the test hook; the seeded copy goes to clear localStorage before every load, which
  // the app moves into the sealed store (and removes) before it starts.
  const key = "socialhub-ui-demo-v1";
  await expect.poll(() => page.evaluate(key => typeof globalThis.__shStored === "function" && !!globalThis.__shStored(key), key)).toBe(true);
  await page.evaluate(() => globalThis.__shFlush());
  const stored = await page.evaluate(key => globalThis.__shStored(key), key);
  await page.addInitScript(({ withTargets, bars, duration, unreadFrom, length, key, stored }) => {
    const saved = JSON.parse(stored);
    const canvas = Object.assign(document.createElement("canvas"), { width: 96, height: 64 });
    const ctx = canvas.getContext("2d");
    ctx.fillStyle = "#36817a";
    ctx.fillRect(0, 0, canvas.width, canvas.height);
    const image = canvas.toDataURL();
    const audio = "/__chat_fixture__/voice.wav";
    const pdf = "/__chat_fixture__/plan.pdf";
    const chat = saved.conversations.find(chat => chat.id === "christopher");
    chat.unread = 0;
    chat.messages = Array.from({ length }, (_, index) => {
      const row = {
        id: `long-${index}`, sequence: index + 1, authorId: index % 2 ? "christopher" : "me",
        text: `Workshop note ${index + 1}: meet at the front entrance.`, time: "09:30",
        sentAt: new Date(Date.UTC(2026, 0, 1, 0, index)).toISOString(),
      };
      switch (index % 40) {
        case 0: return { ...row, text: "", media: [{ kind: "image", width: 96, height: 64,
          local: { thumb: image, feed: image, full: image } }] };
        case 1: return { ...row, text: "", media: [{ kind: "audio", width: 0, height: 0, duration,
          waveform: bars, mime: "audio/wav", local: { full: audio } }] };
        case 2: return { ...row, text: "", media: [{ kind: "file", width: 0, height: 0, pages: 2,
          filename: "Workshop plan.pdf", mime: "application/pdf", local: { full: pdf, thumb: image } }] };
        case 3: return { ...row, text: "https://example.test/workshop",
          linkPreview: { title: "Workshop", description: "Synthetic preview", thumbnail: image } };
        case 4: return { ...row, text: "", call: { media: "audio", outcome: "completed", seconds: 45, outgoing: true } };
        default: return row;
      }
    });
    if (withTargets) {
      Object.assign(chat.messages[125], { text: "", pinnedAt: 1,
        call: { id: "shared-call", media: "audio", outcome: "started", seconds: 0, outgoing: false } });
      Object.assign(chat.messages[4005], { text: "",
        call: { id: "shared-call", media: "audio", outcome: "completed", seconds: 45, outgoing: false } });
      Object.assign(chat.messages[5005], { text: "", callTranscript: { call: "shared-call", media: "audio", rough: true,
        sections: [{ startedAt: 1_700_000_000_000, seconds: 4, lines: [{ speaker: "christopher", at: 0, text: "Distant transcript" }] }] } });
      Object.assign(chat.messages[6005], { text: "", callSummary: { call: "shared-call", bullets: ["Distant call summary"], model: "gemma-4-e2b" } });
      Object.assign(chat.messages[7005], { text: "", messageSummary: {
        target: "long-210", part: "text", text: "Distant text summary", model: "gemma-4-e2b" } });
      // A run of clips from one sender extends past a phone or laptop message window.
      for (let i = 315; i <= 329; i++) {
        const { id, sequence, time, sentAt } = chat.messages[i];
        chat.messages[i] = { id, sequence, time, sentAt, text: "", authorId: i === 329 ? "me" : "christopher",
          media: chat.messages[1].media };
      }
      // This separate navigation case starts with all five rich message types near the viewport.
      // Keep the measured corpus in the opening benchmark identical before and after the change.
      for (let i = 0; i < 5; i++) {
        const { text, media, linkPreview, call } = chat.messages[i];
        Object.assign(chat.messages[9994 + i], { text, media, linkPreview, call });
      }
      chat.messages[9999].replyTo = chat.messages[210].id;
    }
    if (unreadFrom !== undefined) {
      chat.unread = chat.messages.slice(unreadFrom).filter(row => row.authorId !== "me" && !row.system && !row.call && !row.deleted).length;
    }
    saved.selectedChat = "";
    localStorage.setItem(key, JSON.stringify(saved));
  }, { withTargets, unreadFrom, length, key, stored, duration: voice.byteLength / 32_000,
    bars: Array.from({ length: 48 }, (_, index) => {
      const offset = Math.min(voice.length - 2, 78 + 2 * Math.floor((voice.length - 80) / 2 * (index / 48)));
      return Math.round(Math.abs(voice.readInt16LE(offset)) / 128);
    }) });
  await beforeReload?.(page);
  await page.reload();
}
