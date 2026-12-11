import { useEffect, useRef, useState } from "react";
import Modal from "#lib/Modal";
import { startVoice, type VoiceRecording } from "#lib/chat-files";
import { mediaDuration } from "#lib/demo-post-media";
import { MAX_POST_AUDIO_SECONDS, encodePostAudio, type PreparedPostAudio } from "#lib/post-audio";
import { POST_TEXT_LIMIT } from "#lib/post-media-limits";
import { roughTranscript } from "#lib/whistle/engine";
import { t } from "#lib/i18n";
import "./ReportDialog.css";

interface Props {
  onClose: () => void;
  onRecorded: (clip: PreparedPostAudio, transcriptionFailed: boolean) => void;
}

export default function PostAudioRecorder({ onClose, onRecorded }: Props) {
  const [phase, setPhase] = useState<"ready" | "permission" | "recording" | "transcribing">("ready");
  const [error, setError] = useState("");
  const [seconds, setSeconds] = useState(0);
  const recording = useRef<VoiceRecording | null>(null);
  const active = useRef(true);

  useEffect(() => {
    active.current = true;
    return () => {
      active.current = false;
      recording.current?.cancel();
      recording.current = null;
    };
  }, []);

  async function stop() {
    const voice = recording.current;
    if (!voice) return;
    recording.current = null;
    setPhase("transcribing");
    try {
      const { id, file: original } = await voice.stop();
      const clip = await encodePostAudio(original);
      if (!active.current) return;
      const result = await roughTranscript(clip.file, navigator.language).catch(() => undefined);
      if (!active.current) return;
      const text = [...(result?.text.trim() ?? "")].slice(0, POST_TEXT_LIMIT).join("");
      const words = result?.text.trim() === text ? result?.words : undefined;
      onRecorded({ ...clip, id, kind: "audio", transcript: { text, lang: result?.language, words } }, !text);
    } catch {
      if (!active.current) return;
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
    try {
      const voice = await startVoice();
      if (!active.current) { voice.cancel(); return; }
      recording.current = voice;
      setPhase("recording");
    } catch {
      if (!active.current) return;
      setPhase("ready");
      setError(t("composer.audioMicrophoneError"));
    }
  }

  return <Modal aria-label={t("composer.recordAudio")} className="report-dialog" data-component="ReportDialog" onClose={onClose}>
    <h2>{t("composer.recordAudio")}</h2>
    {phase === "recording" && <p>{mediaDuration(seconds)} / {mediaDuration(MAX_POST_AUDIO_SECONDS)}</p>}
    {phase === "transcribing" && <p role="status">{t("composer.audioTranscribing")}</p>}
    {error && <p role="alert">{error}</p>}
    <div className="report-actions">
      <button type="button" className="button outline" onClick={onClose}>{t("common.cancel")}</button>
      {phase !== "transcribing" && <button type="button" className="button primary" disabled={phase === "permission"}
        onClick={() => void (phase === "recording" ? stop() : begin())}>
        {t(phase === "recording" ? "composer.stopAudio" : "composer.startAudio")}
      </button>}
    </div>
  </Modal>;
}
