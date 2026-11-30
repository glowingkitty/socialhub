import type { Message } from "#lib/types";

const line = (call: NonNullable<Message["call"]>, time = "14:05"): { message: Message } => ({
  message: { id: `call-${call.outcome}-${call.seconds}`, authorId: call.outgoing ? "me" : "lena", text: "", time, call },
});
export default line({ media: "audio", outcome: "completed", seconds: 252, outgoing: true });
export const variants = {
  completed: line({ media: "audio", outcome: "completed", seconds: 252, outgoing: true }),
  short: line({ media: "audio", outcome: "completed", seconds: 48, outgoing: false }),
  missed: line({ media: "audio", outcome: "missed", seconds: 0, outgoing: false }),
  noAnswer: line({ media: "audio", outcome: "missed", seconds: 0, outgoing: true }),
  declined: line({ media: "audio", outcome: "declined", seconds: 0, outgoing: true }),
  cancelled: line({ media: "audio", outcome: "cancelled", seconds: 0, outgoing: true }),
};
