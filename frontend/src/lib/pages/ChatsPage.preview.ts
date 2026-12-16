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

// A short, generated PCM clip. All three messages play their own original fixture audio.
function clip(frequency: number) {
  const rate = 8000, samples = rate * 2;
  const bytes = new Uint8Array(44 + samples * 2);
  const wav = new DataView(bytes.buffer);
  bytes.set(new TextEncoder().encode("RIFF"), 0);
  wav.setUint32(4, bytes.length - 8, true);
  bytes.set(new TextEncoder().encode("WAVEfmt "), 8);
  wav.setUint32(16, 16, true);
  wav.setUint16(20, 1, true);
  wav.setUint16(22, 1, true);
  wav.setUint32(24, rate, true);
  wav.setUint32(28, rate * 2, true);
  wav.setUint16(32, 2, true);
  wav.setUint16(34, 16, true);
  bytes.set(new TextEncoder().encode("data"), 36);
  wav.setUint32(40, samples * 2, true);
  for (let i = 0; i < samples; i++) {
    wav.setInt16(44 + i * 2, Math.sin(2 * Math.PI * frequency * i / rate) * 3200, true);
  }
  return "data:audio/wav;base64," + btoa(Array.from(bytes, (byte) => String.fromCharCode(byte)).join(""));
}

function withUnreadPlayback() {
  const chat = demo.conversations.find(({ id }) => id === "christopher");
  if (chat && !chat.messages.some(({ id }) => id === "first-unread-voice")) {
    const incoming = (id: string, text: string, frequency?: number): Message => ({
      id, authorId: "christopher", text, time: "10:41",
      ...(frequency ? { media: [{ ...voice(2), mime: "audio/wav", local: { full: clip(frequency) } }] } : {}),
    });
    const read = Array.from({ length: 10 }, (_, i) => incoming(`read-${i}`, `Earlier message ${i + 1}`));
    const unread = [
      incoming("first-unread-voice", "", 440),
      incoming("second-unread-voice", "", 550),
      incoming("voice-boundary", "That’s everything for the workshop."),
      incoming("third-unread-voice", "", 660),
      ...Array.from({ length: 10 }, (_, i) => incoming(`later-${i}`, `Later message ${i + 1}`)),
    ];
    chat.messages.push(...read, ...unread);
    chat.unread = unread.length;
  }
  return { initialSelectedId: "christopher" };
}

function withReadAloud() {
  const chat = demo.conversations.find(({ id }) => id === "christopher");
  if (chat && !chat.messages.some(({ id }) => id === "speak-first")) {
    chat.messages = [
      { id: "speak-read", authorId: "christopher", text: "The workshop is this weekend.", time: "10:40" },
      { id: "speak-first", authorId: "christopher", text: "Bring the soldering iron.", time: "10:41" },
      { id: "speak-audio", authorId: "christopher", text: "", time: "10:42",
        media: [{ ...voice(2), mime: "audio/wav", local: { full: clip(440) } }] },
      { id: "speak-own", authorId: "me", text: "I’ll bring a spare.", time: "10:43" },
      { id: "speak-last", authorId: "lena", text: "I’ll set up the tables.", time: "10:44" },
      { id: "speak-after", authorId: "me", text: "See you there.", time: "10:45" },
    ];
    chat.unread = 3;
  }
  return { initialSelectedId: "christopher" };
}

export default { initialSelectedId: "" };
export const variants = {
  list: { initialSelectedId: "" },
  detail: { initialSelectedId: "christopher" },
  compactList: { initialSelectedId: "" },
  compactDetail: { initialSelectedId: "christopher" },
  get voiceList() { return withVoiceMessages(); },
  get unreadPlayback() { return withUnreadPlayback(); },
  get readAloud() { return withReadAloud(); },
};
export const layout = "fill";
