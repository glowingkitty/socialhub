/**
 * The one voice recorder: waveform, timer, pause/resume, playback, delete. The chat composer and
 * the post composer both show this strip over the recording kept in voice-session.ts; the send
 * button belongs to the host. Native: VoiceStrip.swift.
 */
import { useRef, useState } from "react";
import { MAX_VOICE_SECONDS, VOICE_WARN_SECONDS, voicePulseMinute } from "#lib/chat-files";
import { mediaClock } from "#lib/chat-media";
import { pauseRecording, resumeRecording, useVoice, type VoiceLive, type VoicePreview } from "#lib/voice-session";
import { REFINED } from "#lib/refined";
import Lucide from "./Lucide";
import { t } from "#lib/i18n";
import "./MessageComposer.css";

export function VoiceTimer({ elapsed }: { elapsed: number }) {
  const left = MAX_VOICE_SECONDS - elapsed;
  const warn = left <= VOICE_WARN_SECONDS;
  const pulse = voicePulseMinute(elapsed);
  return (
    <span className="voice-time" role="timer" aria-label={t("chats.a11yRecordingTime")} data-warn={warn || undefined} data-pulse={pulse ?? undefined} data-component="MessageComposer">
      {warn ? t("chats.voiceTimeLeft", { time: mediaClock(Math.max(0, left)) }) : mediaClock(elapsed)}
    </span>
  );
}

export default function VoiceStrip({ chatId, busy, onDiscard }: { chatId: string; busy?: string; onDiscard: () => void }) {
  const voices = useVoice();
  const preview = voices.previews[chatId];
  const voice: VoiceLive | ({ phase: "preview" } & VoicePreview) | null = voices.live?.chatId === chatId ? voices.live
    : preview ? { phase: "preview", ...preview } : null;
  const [previewPlaying, setPreviewPlaying] = useState(false);
  const previewAudio = useRef<HTMLAudioElement>(null);
  if (!voice) return null;
  const playbackUrl = voice.phase === "preview" ? voice.url
    : voice.phase === "paused" ? voice.playbackUrl : undefined;
  function previewPlayer() {
    return <>
      <button type="button" className="voice-play" disabled={!playbackUrl}
        aria-label={previewPlaying ? t("chats.a11yPausePlayback") : t("chats.a11yPlayRecording")}
        onClick={() => {
          const audio = previewAudio.current;
          if (!audio) return;
          if (audio.paused) void audio.play().catch(() => setPreviewPlaying(false));
          else audio.pause();
        }} data-component="MessageComposer">
        {previewPlaying ? "❚❚" : "▶"}
      </button>
      {playbackUrl && <audio ref={previewAudio} src={playbackUrl} onPlay={() => setPreviewPlaying(true)}
        onPause={() => setPreviewPlaying(false)} onEnded={() => setPreviewPlaying(false)} />}
    </>;
  }
  return (
          <div className="voice-strip" data-phase={voice.phase} data-component="MessageComposer">
            <button type="button" className="voice-cancel" aria-label={voice.phase === "preview" ? t("chats.a11yDeleteRecording") : t("chats.a11yCancelRecording")}
              onClick={() => { previewAudio.current?.pause(); setPreviewPlaying(false); onDiscard(); }} data-component="MessageComposer">
              {REFINED ? <Lucide name="x" size={24} /> : <svg viewBox="0 0 24 24" width="20" height="20" aria-hidden="true"><path d="M5 7h14M10 7V5h4v2m-6 0 1 12h6l1-12" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" /></svg>}
            </button>
            {busy ? (
              <span className="voice-recovered" role="status" data-component="MessageComposer">{busy}</span>
            ) : voice.phase === "preview" ? (
              <>
                {previewPlayer()}
                <span className="voice-bars" aria-hidden="true" data-component="MessageComposer">
                  {(voice.prepared.waveform ?? []).map((bar, i) => <span key={i} style={{ height: `${12 + (bar / 255) * 88}%` }} />)}
                </span>
                <span className="voice-time" data-component="MessageComposer">{mediaClock(voice.prepared.duration ?? 0)}</span>
                {voice.recovered ? <span className="voice-recovered" role="status" data-component="MessageComposer">{t("chats.voiceRecovered")}</span> : null}
              </>
            ) : voice.phase === "finishing" ? (
              <span className="voice-recovered" role="status" data-component="MessageComposer">{t("chats.voiceShortening")}</span>
            ) : (
              <>
                <span className="voice-dot" aria-hidden="true" data-paused={voice.phase === "paused" || undefined} data-component="MessageComposer" />
                {voice.phase === "paused" && previewPlayer()}
                {voice.phase === "paused" && <span className="sr-only" role="status">{voice.interrupted ? t("chats.voicePausedInterrupted") : t("chats.voicePaused")}</span>}
                <span className="voice-bars live" role="img" aria-label={t("chats.a11yRecordingLevel")} data-component="MessageComposer">
                  {voice.levels.map((level, i) => <span key={i} style={{ height: `${12 + level * 88}%` }} />)}
                </span>
                <VoiceTimer elapsed={voice.elapsed} />
                {voice.phase === "recording" || voice.phase === "paused" ? (
                  <button type="button" className="voice-pause" aria-label={voice.phase === "paused" ? t("chats.a11yResumeRecording") : t("chats.a11yPauseRecording")}
                    onClick={voice.phase === "paused" ? () => { previewAudio.current?.pause(); setPreviewPlaying(false); resumeRecording(); } : pauseRecording} data-component="MessageComposer">
                    {voice.phase === "paused"
                      ? <svg viewBox="0 0 24 24" width="16" height="16" aria-hidden="true"><circle cx="12" cy="12" r="6" fill="#d33" /></svg>
                      : <svg viewBox="0 0 24 24" width="16" height="16" aria-hidden="true"><path fill="currentColor" d="M7 5h4v14H7zm6 0h4v14h-4z" /></svg>}
                  </button>
                ) : null}

              </>
            )}
          </div>
  );
}
