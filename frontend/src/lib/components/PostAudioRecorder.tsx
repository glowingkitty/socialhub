/**
 * Recording for a post: the chat's recorder (VoiceStrip over voice-session.ts), then the clip is
 * converted and transcribed on this device. Native: PostAudioRecorder.swift.
 */
import { useEffect, useRef, useState } from "react";
import VoiceStrip from "./VoiceStrip";
import { cancelRecording, clearPreview, showingChat, startRecording, stopRecording, useVoice, voiceState } from "#lib/voice-session";
import { MAX_POST_AUDIO_SECONDS, encodePostAudio, type PreparedPostAudio } from "#lib/post-audio";
import { POST_TEXT_LIMIT } from "#lib/post-media-limits";
import { roughTranscript } from "#lib/whistle/engine";
import { t } from "#lib/i18n";
import "./PostAudioRecorder.css";

const DRAFT = "post-draft";

interface Props {
  onClose: () => void;
  onRecorded: (clip: PreparedPostAudio, transcriptionFailed: boolean) => void;
}

function discard() {
  if (voiceState().live?.chatId === DRAFT) cancelRecording();
  void clearPreview(DRAFT);
}

export default function PostAudioRecorder({ onClose, onRecorded }: Props) {
  const voices = useVoice();
  const live = voices.live?.chatId === DRAFT ? voices.live : null;
  const preview = voices.previews[DRAFT];
  const [transcribing, setTranscribing] = useState(false);
  const [error, setError] = useState("");
  const active = useRef(true);
  const finishing = useRef(false);

  useEffect(() => {
    active.current = true;
    const hide = showingChat(DRAFT);
    void startRecording(DRAFT, t("composer.recordAudio")).then((started) => {
      if (!started && active.current && voiceState().live?.chatId !== DRAFT) setError(t("composer.audioMicrophoneError"));
    });
    return () => {
      active.current = false;
      discard();
      hide();
    };
  }, []);

  async function finish() {
    if (finishing.current) return;
    finishing.current = true;
    try {
      const recorded = voiceState().previews[DRAFT] ?? await stopRecording();
      if (!active.current) return;
      if (!recorded) { setError(t("composer.audioRecordingError")); return; }
      setTranscribing(true);
      const { id, file } = recorded.prepared;
      const clip = await encodePostAudio(file);
      if (!active.current) return;
      const result = await roughTranscript(clip.file, navigator.language).catch(() => undefined);
      if (!active.current) return;
      const text = [...(result?.text.trim() ?? "")].slice(0, POST_TEXT_LIMIT).join("");
      const words = result?.text.trim() === text ? result?.words : undefined;
      onRecorded({ ...clip, id, kind: "audio", transcript: { text, lang: result?.language, words } }, !text);
    } catch {
      if (active.current) setError(t("composer.audioRecordingError"));
    } finally {
      finishing.current = false;
      if (active.current) setTranscribing(false);
    }
  }

  useEffect(() => {
    if (live && live.elapsed >= MAX_POST_AUDIO_SECONDS) void finish();
  }, [live?.elapsed]);

  return <section aria-label={t("composer.recordAudio")} className="composer-record-audio">
    <div className="composer-record-row">
      <VoiceStrip chatId={DRAFT} busy={transcribing ? t("composer.audioTranscribing") : undefined}
        onDiscard={() => { discard(); onClose(); }} />
      {/* Nothing is recording (refused, no microphone, failed): the way back instead of a dead Done. */}
      {error && !live && !preview ? <button type="button" className="button" onClick={onClose}>{t("common.cancel")}</button> : <button type="button" className="button primary" data-post-audio-done
        disabled={transcribing || !(preview || live?.phase === "recording" || live?.phase === "paused")}
        onClick={() => void finish()}>{t("common.done")}</button>}
    </div>
    {error && <p role="alert">{error}</p>}
  </section>;
}
