import { demo } from "#lib/demo";
import type { ChatMedia, Message } from "#lib/types";

// `voiceList`: the latest message in three chats is a voice message (docs/specs/voice-transcription.md
// "Previews"): received with the sender's transcript, sent by you with yours, and one without a
// transcript yet. Added to the demo only when this variant opens.
const voice = (seconds: number, text?: string, lang = "en"): ChatMedia => ({
  kind: "audio", width: 1, height: 1, duration: seconds, mime: "audio/mp4", filename: "Voice message.m4a",
  waveform: Array.from({ length: 48 }, (_, i) => 60 + ((i * 53) % 180)), ...(text ? { transcript: { text, lang } } : {}),
});
function withVoiceMessages() {
  const add = (chatId: string, message: Message) => {
    const chat = demo.conversations.find((c) => c.id === chatId);
    if (chat && !chat.messages.some((m) => m.id === message.id)) chat.messages.push(message);
  };
  add("christopher", { id: "voice-list-christopher", authorId: "christopher", text: "", time: "10:41",
    media: [voice(7, "Hey, are we still meeting at the workshop on Friday? I can bring the soldering station and the little lamp, just tell me when you'll be there.")] });
  add("lena", { id: "voice-list-lena", authorId: "me", text: "", time: "10:38",
    media: [voice(23, "Bin gleich da, bring bitte die Gießkanne mit. Wir fangen mit den Tomaten an.", "de")] });
  add("makers", { id: "voice-list-makers", authorId: "ellie", text: "", time: "10:35", media: [voice(12)] });
  return { initialSelectedId: "" };
}

export default { initialSelectedId: "" };
export const variants = {
  list: { initialSelectedId: "" },
  detail: { initialSelectedId: "christopher" },
  compactList: { initialSelectedId: "" },
  compactDetail: { initialSelectedId: "christopher" },
  get voiceList() { return withVoiceMessages(); },
};
export const layout = "fill";
