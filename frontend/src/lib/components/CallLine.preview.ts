import type { Message } from "#lib/types";

const line = (call: NonNullable<Message["call"]>, time = "14:05", by?: string): { message: Message; by?: string } => ({
  message: { id: `call-${call.outcome}-${call.seconds}`, authorId: call.outgoing ? "me" : "lena", text: "", time, call },
  ...(by ? { by } : {}),
});
export default line({ media: "audio", outcome: "completed", seconds: 252, outgoing: true });
export const variants = {
  completed: line({ media: "audio", outcome: "completed", seconds: 252, outgoing: true }),
  short: line({ media: "audio", outcome: "completed", seconds: 48, outgoing: false }),
  missed: line({ media: "audio", outcome: "missed", seconds: 0, outgoing: false }),
  noAnswer: line({ media: "audio", outcome: "missed", seconds: 0, outgoing: true }),
  declined: line({ media: "audio", outcome: "declined", seconds: 0, outgoing: true }),
  cancelled: line({ media: "audio", outcome: "cancelled", seconds: 0, outgoing: true }),
  groupStarted: line({ media: "video", outcome: "started", seconds: 0, outgoing: false, group: true }, "14:05", "Lena"),
  groupCompleted: line({ media: "audio", outcome: "completed", seconds: 720, outgoing: true, group: true }),
  groupMissed: line({ media: "audio", outcome: "missed", seconds: 0, outgoing: false, group: true }, "14:05", "Sam"),
};
