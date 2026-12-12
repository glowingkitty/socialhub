import { useEffect, useRef, useState } from "react";
import { startVoice, type VoiceRecording } from "#lib/chat-files";
import { mediaDuration } from "#lib/demo-post-media";
import { MAX_POST_AUDIO_SECONDS, encodePostAudio, type PreparedPostAudio } from "#lib/post-audio";
import { POST_TEXT_LIMIT } from "#lib/post-media-limits";
import { roughTranscript } from "#lib/whistle/engine";
import { t } from "#lib/i18n";
import "./PostAudioRecorder.css";

interface Props {
  autoStart?: boolean;
  onClose: () => void;
  onRecorded: (clip: PreparedPostAudio, transcriptionFailed: boolean) => void;
}

export default function PostAudioRecorder({ autoStart = false, onClose, onRecorded }: Props) {
  const [phase, setPhase] = useState<"ready" | "permission" | "recording" | "transcribing">("ready");
  const [error, setError] = useState("");
  const [seconds, setSeconds] = useState(0);
  const recording = useRef<VoiceRecording | null>(null);
  const active = useRef(true);
  const generation = useRef(0);

  useEffect(() => {
    active.current = true;
    if (autoStart) void begin();
    return () => {
      active.current = false;
      generation.current++;
      recording.current?.cancel();
      recording.current = null;
    };
  }, [autoStart]);

  async function stop() {
    const voice = recording.current;
    if (!voice) return;
    recording.current = null;
    setPhase("transcribing");
    const request = generation.current;
    try {
      const { id, file: original } = await voice.stop();
      const clip = await encodePostAudio(original);
      if (!active.current || request !== generation.current) return;
      const result = await roughTranscript(clip.file, navigator.language).catch(() => undefined);
      if (!active.current || request !== generation.current) return;
      const text = [...(result?.text.trim() ?? "")].slice(0, POST_TEXT_LIMIT).join("");
      const words = result?.text.trim() === text ? result?.words : undefined;
      onRecorded({ ...clip, id, kind: "audio", transcript: { text, lang: result?.language, words } }, !text);
    } catch {
      if (!active.current || request !== generation.current) return;
      setPhase("ready");
      setError(t("composer.audioRecordingError"));
    }
  }

  useEffect(() => {
    if (phase !== "recording") return;
    const timer = window.setInterval(() => {
      const voice = recording.current;
      if (!voice) return;
      setSeconds(voice.elapsed());
      if (voice.paused() || voice.elapsed() >= MAX_POST_AUDIO_SECONDS) void stop();
    }, 100);
    return () => clearInterval(timer);
  }, [phase]);

  async function begin() {
    setError("");
    setSeconds(0);
    setPhase("permission");
    const request = ++generation.current;
    try {
      const voice = await startVoice();
      if (!active.current || request !== generation.current) { voice.cancel(); return; }
      recording.current = voice;
      setPhase("recording");
    } catch {
      if (!active.current || request !== generation.current) return;
      setPhase("ready");
      setError(t("composer.audioMicrophoneError"));
    }
  }

  return <section aria-label={t("composer.recordAudio")} className="composer-record-audio">
    <h2>{t("composer.recordAudio")}</h2>
    {phase === "recording" && <p>{mediaDuration(seconds)} / {mediaDuration(MAX_POST_AUDIO_SECONDS)}</p>}
    {phase === "transcribing" && <p role="status">{t("composer.audioTranscribing")}</p>}
    {error && <p role="alert">{error}</p>}
    <div className="composer-picker">
      <button type="button" className="button outline" onClick={onClose}>{t("common.cancel")}</button>
      {(phase === "ready" || phase === "recording") && <button type="button" className="button primary"
        onClick={() => void (phase === "recording" ? stop() : begin())}>
        {t(phase === "recording" ? "composer.stopAudio" : "composer.startAudio")}
      </button>}
    </div>
  </section>;
}
