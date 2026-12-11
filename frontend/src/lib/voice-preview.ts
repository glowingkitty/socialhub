/**
 * A voice message's line in the chat list and in notifications (docs/specs/voice-transcription.md
 * "Previews"). The transcript is the one made on the sender's device and sent encrypted with the
 * audio, else this account's saved fallback; nothing is sent to a server for it. Same text as
 * core `notifications::voice_preview` and Apple `ChatMediaLogic.voicePreview`.
 */
import { t } from "./i18n";

/** "0:07", "1:13" (voice message lengths). */
export function voiceClock(seconds = 0): string {
  const s = Math.round(seconds);
  return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, "0")}`;
}
/**
 * A voice message's preview (docs/specs/voice-transcription.md "Previews"; core `voice_preview`,
 * Apple `ChatMediaLogic.voicePreview`): "🎤 0:07 · <transcript>", else "Voice message · 0:07".
 */
export function voicePreview(seconds: number | undefined, transcript?: string | null): string {
  const text = (transcript ?? "").split(/\s+/).filter(Boolean).join(" ");
  return text ? `🎤 ${voiceClock(seconds)} · ${text}` : t("voice.preview", { time: voiceClock(seconds) });
}
