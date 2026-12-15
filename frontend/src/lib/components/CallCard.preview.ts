import { chatEntries, type CallCard } from "#lib/calls/call-card";
import type { CallTranscriptSection, Message } from "#lib/types";

// 13 Dec 2026, 10:41 local time is not fixed here: times show as the preview browser's clock.
const START = Date.UTC(2026, 11, 13, 9, 41, 0);
const LENA = "preview-lena";
const iso = (ms: number) => new Date(ms).toISOString();
const sections: CallTranscriptSection[] = [
  {
    startedAt: START + 2_000, seconds: 42, lines: [
      { speaker: LENA, at: 0, text: "So, are we still on for Saturday morning?" },
      { speaker: "me", at: 3, text: "Yes, nine o’clock at the market works for me." },
      { speaker: LENA, at: 7, text: "Great. I’ll bring the bikes if you bring coffee." },
    ],
  },
  {
    startedAt: START + 180_000, seconds: 40, lines: [
      { speaker: "me", at: 1, text: "Should we ask Sam to join us?" },
      { speaker: LENA, at: 4, text: "Good idea, I’ll message him tonight." },
      { speaker: LENA, at: 16, text: "One more thing: the bike shop closes at noon on Saturdays, so we pick up the trailer first." },
      { speaker: "me", at: 30, text: "Then let’s meet at half past eight at the shop and ride to the market together." },
    ],
  },
];
const call = (outcome: "started" | "completed", at: number, seconds = 0, media: "audio" | "video" = "audio", group = false): Message => ({
  id: `call-${outcome}`, authorId: "me", text: "", time: "", sentAt: iso(at), call: { media, outcome, seconds, outgoing: true, ...(group ? { group } : {}) },
});
const END = START + 1_017_000; // 16 min 57 s
const transcript = (extra: Partial<NonNullable<Message["callTranscript"]>> = {}, media: "audio" | "video" = "audio"): Message => ({
  id: "transcript", authorId: LENA, text: "Call transcript", time: "", sentAt: iso(END + 3_000), callTranscript: { media, sections, call: "c1", ...extra },
});
const summary: Message = {
  id: "summary", authorId: LENA, text: "AI summary of the call", time: "", sentAt: iso(END + 9_000),
  callSummary: { call: "c1", bullets: ["Meet at the bike shop at half past eight on Saturday and ride to the market together. Lena brings the bikes and messages Sam tonight, and you bring coffee."], model: "gemma-4-e2b" },
};
const card = (messages: Message[], now = END + 600_000) => {
  const entry = chatEntries(messages).find((e) => e.kind === "call") as { card: CallCard };
  return { card: entry.card, otherName: "Lena", otherAvatar: "", now };
};
const full = [call("started", START), call("completed", END, 1017)];

export default card([...full, transcript(), summary]);
export const variants = {
  summary: card([...full, transcript(), summary]),
  summarising: card([...full, transcript()], END + 10_000),
  preview: card([...full, transcript({ rough: true })]),
  late: card([...full, transcript()]),
  details: card([call("started", START), call("completed", START + 12_000, 12)]),
  video: card([call("started", START, 0, "video"), call("completed", END, 1017, "video"), transcript({}, "video"), summary]),
  ongoing: card([call("started", START)]),
  group: card([call("started", START, 0, "audio", true), call("completed", START + 720_000, 720, "audio", true)]),
  truncated: card([...full, transcript({ truncated: true, rough: true })]),
};
