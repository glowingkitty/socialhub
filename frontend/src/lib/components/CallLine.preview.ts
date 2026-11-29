import type { Message } from "#lib/types";

const onCall = () => document.dispatchEvent(new CustomEvent("preview-action", { detail: "call back" }));
const line = (text: string, call: NonNullable<Message["call"]>): { message: Message; onCall: () => void } => ({
  message: { id: `call-${text}`, authorId: call.outgoing ? "me" : "lena", text, time: "14:05", call },
  onCall,
});
export default line("Voice call · 4:12", { media: "audio", outcome: "completed", seconds: 252, outgoing: true });
export const variants = {
  completed: line("Voice call · 4:12", { media: "audio", outcome: "completed", seconds: 252, outgoing: true }),
  missed: line("Missed voice call", { media: "audio", outcome: "missed", seconds: 0, outgoing: false }),
  noAnswer: line("Missed voice call", { media: "audio", outcome: "missed", seconds: 0, outgoing: true }),
  declined: line("Declined voice call", { media: "audio", outcome: "declined", seconds: 0, outgoing: true }),
};
