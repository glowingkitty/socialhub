/**
 * The recording pill (docs/specs/chat-files.md "Recording while you move around"): while a voice
 * message is being recorded and you are somewhere else in the app, a compact pill at the top of
 * every screen shows a red dot, the running time and the chat ("● 0:42 · Anna"). Tapping it goes
 * back to that chat with the recording controls; Stop (the recording waits there to be sent) and
 * Cancel work from the pill too. It sits above the bars that hide while scrolling, so it never
 * hides with them. Also the "finish your voice message first" dialog (a call, or a recording in
 * another chat). Apple: `VoiceRecordingPill.swift`.
 */
import { useEffect } from "react";
import Modal from "#lib/Modal";
import { mediaClock } from "#lib/chat-media";
import {
  cancelRecording, dismissVoiceBlock, openRecordingChat, pauseRecording, resumeRecording, stopRecording, useVoice,
} from "#lib/voice-session";
import { notify } from "#lib/demo";
import { t } from "#lib/i18n";
import "./VoiceRecordingPill.css";

export default function VoiceRecordingPill() {
  const { live, shown, blocked } = useVoice();
  const visible = !!live && !shown.includes(live.chatId);
  useEffect(() => {
    document.documentElement.toggleAttribute("data-voice-pill", visible);
    return () => document.documentElement.removeAttribute("data-voice-pill");
  }, [visible]);

  async function stop() {
    if (!live) return;
    const title = live.title;
    await stopRecording();
    notify(t("voice.readyToSend", { name: title }));
  }

  return (
    <>
      {visible && live ? (
        <div className="voice-pill" role="group" aria-label={t("voice.a11yRecordingFor", { name: live.title })} data-phase={live.phase} data-component="VoiceRecordingPill">
          <button type="button" className="voice-pill-open" onClick={openRecordingChat}
            aria-label={live.phase === "paused"
              ? t("voice.a11yBackToRecordingPaused", { name: live.title, time: mediaClock(live.elapsed) })
              : t("voice.a11yBackToRecording", { name: live.title, time: mediaClock(live.elapsed) })} data-component="VoiceRecordingPill">
            <span className="voice-pill-dot" aria-hidden="true" data-component="VoiceRecordingPill" />
            <span className="voice-pill-time" role="timer" aria-label={t("voice.a11yRecordingTime")} data-component="VoiceRecordingPill">{mediaClock(live.elapsed)}</span>
            <span className="voice-pill-name" aria-hidden="true" data-component="VoiceRecordingPill">· {live.title}</span>
          </button>
          {live.phase === "recording" || live.phase === "paused" ? (
            <>
              <button type="button" className="voice-pill-button" onClick={live.phase === "paused" ? resumeRecording : pauseRecording}
                aria-label={live.phase === "paused" ? t("voice.resumeRecording") : t("voice.pauseRecording")} data-component="VoiceRecordingPill">
                {live.phase === "paused"
                  ? <svg viewBox="0 0 24 24" width="14" height="14" aria-hidden="true"><circle cx="12" cy="12" r="7" fill="currentColor" /></svg>
                  : <svg viewBox="0 0 24 24" width="14" height="14" aria-hidden="true"><path fill="currentColor" d="M7 5h4v14H7zm6 0h4v14h-4z" /></svg>}
              </button>
              <button type="button" className="voice-pill-button stop" onClick={() => void stop()} aria-label={t("voice.stopRecording")} data-component="VoiceRecordingPill">
                <svg viewBox="0 0 24 24" width="12" height="12" aria-hidden="true"><rect x="5" y="5" width="14" height="14" rx="2" fill="currentColor" /></svg>
              </button>
            </>
          ) : null}
          <button type="button" className="voice-pill-button" onClick={cancelRecording} aria-label={t("voice.cancelRecording")} data-component="VoiceRecordingPill">
            <svg viewBox="0 0 24 24" width="14" height="14" aria-hidden="true"><path d="M6 6l12 12M18 6 6 18" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" /></svg>
          </button>
        </div>
      ) : null}
      {blocked && live ? (
        <Modal aria-labelledby="voice-block-title" className="voice-block" onClose={dismissVoiceBlock} role="alertdialog" data-component="VoiceRecordingPill">
          <h2 id="voice-block-title" data-component="VoiceRecordingPill">{t("voice.blockTitle")}</h2>
          <p data-component="VoiceRecordingPill">
            {blocked.reason === "call" ? t("voice.blockBodyCall", { name: live.title }) : t("voice.blockBodyVoice", { name: live.title })}
          </p>
          <div className="voice-block-actions" data-component="VoiceRecordingPill">
            {shown.includes(live.chatId) ? (
              // Already in that chat: its controls are right there.
              <button type="button" className="primary" onClick={dismissVoiceBlock} autoFocus data-component="VoiceRecordingPill">{t("common.ok")}</button>
            ) : (
              <>
                <button type="button" onClick={dismissVoiceBlock} data-component="VoiceRecordingPill">{t("voice.notNow")}</button>
                <button type="button" className="primary" onClick={openRecordingChat} autoFocus data-component="VoiceRecordingPill">{t("voice.goToRecording")}</button>
              </>
            )}
          </div>
        </Modal>
      ) : null}
    </>
  );
}
