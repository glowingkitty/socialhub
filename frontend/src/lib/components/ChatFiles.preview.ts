import pdfPreview from "./ChatPdfViewer.preview";
import type { ChatMedia, Conversation, Message, VoiceTranscript } from "#lib/types";

// A generated voice message (no recorded or licensed audio): a soft tone whose loudness follows
// the waveform, as a WAV data URL made here.
function tone(seconds: number, bars: number[]) {
  const rate = 8000, n = Math.round(seconds * rate);
  const data = new DataView(new ArrayBuffer(44 + n * 2));
  const text = (at: number, s: string) => [...s].forEach((c, i) => data.setUint8(at + i, c.charCodeAt(0)));
  text(0, "RIFF"); data.setUint32(4, 36 + n * 2, true); text(8, "WAVEfmt "); data.setUint32(16, 16, true);
  data.setUint16(20, 1, true); data.setUint16(22, 1, true); data.setUint32(24, rate, true); data.setUint32(28, rate * 2, true);
  data.setUint16(32, 2, true); data.setUint16(34, 16, true); text(36, "data"); data.setUint32(40, n * 2, true);
  for (let i = 0; i < n; i++) {
    const level = bars[Math.floor((i / n) * bars.length)] / 255;
    data.setInt16(44 + i * 2, Math.round(Math.sin((2 * Math.PI * 220 * i) / rate) * level * 9000), true);
  }
  let binary = "";
  new Uint8Array(data.buffer).forEach((b) => { binary += String.fromCharCode(b); });
  return `data:audio/wav;base64,${btoa(binary)}`;
}
const bars = Array.from({ length: 64 }, (_, i) => Math.round(60 + 160 * Math.abs(Math.sin(i * 0.37)) * (i % 7 === 0 ? 0.4 : 1)));
const voice = (seconds: number, transcript?: VoiceTranscript, waveform = bars): ChatMedia => {
  const full = tone(seconds, waveform);
  return { kind: "audio", width: 1, height: 1, duration: seconds, waveform, mime: "audio/wav", filename: "Voice message.wav", local: { full }, ...(transcript ? { transcript } : {}) };
};
const chat: Conversation = { id: "preview-voice", personIds: ["lena"], title: "Lena", unread: 0, messages: [] };
const message = (id: string, media: ChatMedia[], extra: Partial<Message> = {}): Message => ({ id, authorId: "lena", text: "", time: "14:05", media, ...extra });
const onOpen = (index: number) => document.dispatchEvent(new CustomEvent("preview-action", { detail: `open ${index}` }));
const short: VoiceTranscript = { text: "Bin gleich da, bring die Lampe mit!", lang: "de" };
const long: VoiceTranscript = {
  text: "Hey, quick update about Friday: the workshop moves to the big room because twelve people signed up. "
    + "Can you bring the little lamp and the soldering station? I'll be there from five to set up the tables, and we can grab food afterwards.\n"
    + "The side door will stay open until eight. Please leave the room key with the caretaker when you leave.",
  lang: "en",
};

export default { chat, message: message("v-short", [voice(4, short)]), onOpen };
const sample = { filename: pdfPreview.name, mime: "application/pdf", size: 270 * 1024, pages: 2 };
const firstPage = await (async () => {
  const { makeDocumentPreview } = await import("#lib/document-preview");
  const file = await fetch(pdfPreview.url).then((response) => response.blob());
  const rendered = await makeDocumentPreview(file, sample.filename, sample.mime);
  return rendered ? URL.createObjectURL(rendered.thumbnail) : undefined;
})();

export const variants = {
  pdf: {
    chat, message: message("pdf", [{ kind: "file", width: 1, height: 1, ...sample, thumbnail: true,
      local: { full: pdfPreview.url, thumb: firstPage }, summary: ["The workshop starts at 10:00 on Saturday."] }]), onOpen,
  },
  pauses: { chat, message: message("v-pauses", [voice(10, { text: "One. Two. Three.", lang: "en" },
    [160, 0, 0, 0, 0, 0, 0, 180, 0, 200])]), onOpen },
  // Shortened on the sender's device before sending: the small "Pauses removed" note.
  pausesRemoved: { chat, message: message("v-pauses-removed", [{ ...voice(6, { text: "One. Two. Three.", lang: "en" }), pausesRemoved: true }]), onOpen },
  pausesUntranscribed: { chat, message: message("v-pauses-untranscribed", [voice(10, undefined,
    [160, 0, 0, 0, 0, 0, 0, 180, 0, 200])]), onOpen },
  summary: {
    chat, message: message("v-summary", [voice(12, long)]), onOpen,
    voiceSummaries: { 0: ["Bring the lamp and soldering station for Friday’s workshop in the big room.", "Setup starts at five."] },
  },
  long: { chat, message: message("v-long", [voice(12, long)]), onOpen },
  multiPart: { chat, message: message("v-multi-part", [voice(12, {
    lang: "en", text: long.text.repeat(18) + " Correction: the caretaker will collect the room key on Friday.",
  })]), onOpen },
  untranscribed: { chat, message: message("v-none", [voice(6)]), onOpen },
  /**
   * Proof recordings of the real transcriber only: its audio is served by the proof steps
   * (frontend/scripts/proof-steps/whistle.mjs, a synthetic speech clip fetched at run time,
   * never committed); elsewhere it does not load.
   */
  speech: { chat, message: message("v-speech", [{ ...voice(5), local: { full: "/dev/proof-speech.wav" } }]), onOpen },
  /** Made by the web's in-browser model (docs/specs/voice-transcription.md "Web"). */
  rough: { chat, message: message("v-rough", [voice(6, { text: "Bin gleich da, bring die Lampe mit.", lang: "de", rough: true })]), onOpen },
  mine: { chat, message: message("v-mine", [voice(5, short)], { authorId: "me" }), onOpen },
};
