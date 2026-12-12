import type { CallTranscriptSection, Message } from "#lib/types";

const START = 1_764_400_000_000;
const LENA = "preview-lena";
const first: CallTranscriptSection = {
  startedAt: START, seconds: 42, lines: [
    { speaker: LENA, at: 0, text: "So, are we still on for Saturday morning?" },
    { speaker: "me", at: 3, text: "Yes, nine o’clock at the market works for me." },
    { speaker: LENA, at: 7, text: "Great. I’ll bring the bikes if you bring coffee." },
  ],
};
const second: CallTranscriptSection = {
  startedAt: START + 180_000, seconds: 18, lines: [
    { speaker: "me", at: 1, text: "Should we ask Sam to join us?" },
    { speaker: LENA, at: 4, text: "Good idea, I’ll message him tonight." },
  ],
};
const long: CallTranscriptSection = {
  startedAt: START + 240_000, seconds: 95, lines: [
    { speaker: LENA, at: 2, text: "One more thing: the bike shop closes at noon on Saturdays, so we should pick up the trailer first." },
    { speaker: "me", at: 9, text: "Then let’s meet at half past eight at the shop instead and ride to the market together." },
    { speaker: LENA, at: 16, text: "Perfect. I’ll text Sam the new time." },
    { speaker: "me", at: 21, text: "Great, see you then!" },
  ],
};
const item = (sections: CallTranscriptSection[], extra: Partial<NonNullable<Message["callTranscript"]>> = {}, summaryPending = false) => ({
  otherName: "Lena", otherAvatar: "", summaryPending,
  message: {
    id: `transcript-${sections.length}`, authorId: LENA, time: "14:05",
    text: "Call transcript",
    callTranscript: { media: "audio", sections, ...extra },
  } satisfies Message,
});
export default item([first, second, long]);
export const variants = {
  long: item([first, second, long]),
  twoSections: item([first, second]),
  oneSection: item([first]),
  empty: item([{ startedAt: START, seconds: 6, lines: [] }]),
  truncated: item([first], { truncated: true, media: "video" }),
  roughPending: item([first], { rough: true, call: "c1" }, true),
};
