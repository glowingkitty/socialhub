/**
 * Ongoing call indicators (docs/specs/calls.md "While a call runs"), for a minimised call:
 * - `CallPill`: everywhere except the call's chat, a pill centred at the top of the screen
 *   (between ••• and the share and profile buttons) with a pulsing dot and the running time.
 *   Tapping it opens the chat with the call. Below the voice recording pill when both show.
 * - `CallHeaderControl`: inside the call's chat, the header's call buttons become a compact
 *   control with the running time (back to the full-screen call) and an end-call button.
 * Apple: `CallPillView`, `CallHeaderControl` in `CallViews.swift`.
 */
import { useEffect, useState } from "react";
import { t } from "#lib/i18n";
import { useStore } from "#lib/store";
import { useVoice } from "#lib/voice-session";
import { openPanel } from "#lib/panels";
import { calls, callStatus, hangUp, restoreCall, type CallView } from "#lib/calls/state";
import { transcribeOn } from "#lib/calls/transcribe";
import CallIcon from "./CallIcons";
import "./CallScreen.css";
import "./CallTranscribe.css";

function useTicking(running: boolean) {
  const [now, setNow] = useState(Date.now());
  useEffect(() => {
    if (!running) return;
    const timer = setInterval(() => setNow(Date.now()), 1000);
    return () => clearInterval(timer);
  }, [running]);
  return now;
}
/** The call is minimised and still running or ringing. */
export function minimizedCall(): CallView | null {
  const call = calls.current;
  return call && calls.minimized && call.phase !== "ended" && call.phase !== "incoming" ? call : null;
}

export default function CallPill() {
  useStore();
  const { shown } = useVoice();
  const call = minimizedCall();
  const visible = !!call && !shown.includes(call.chatId);
  const now = useTicking(visible);
  useEffect(() => {
    document.documentElement.toggleAttribute("data-call-pill", visible);
    return () => document.documentElement.removeAttribute("data-call-pill");
  }, [visible]);
  if (!call || !visible) return null;
  const status = callStatus(call, now);
  // The call is being transcribed: a constant reminder, also while minimised.
  const transcribing = transcribeOn(call.transcribe);
  return (
    <button
      type="button"
      className="call-pill"
      onClick={() => openPanel({ kind: "chat", id: call.chatId })}
      aria-label={transcribing ? t("calls.a11yPillTranscribed", { name: call.title, status }) : t("calls.a11yPill", { name: call.title, status })}
      data-component="CallPill"
    >
      <span className="call-pill-dot" aria-hidden="true" />
      <span className="call-pill-time" role="timer">{status}</span>
      <span className="call-pill-name" aria-hidden="true">· {call.title}</span>
      {call.screen ? <span className="call-pill-sharing" aria-hidden="true">{t("calls.pillSharing")}</span> : null}
      {transcribing ? <span className="call-pill-sharing call-pill-transcribing" aria-hidden="true">{t("calls.transcribing")}</span> : null}
    </button>
  );
}

/** In the call's chat header while minimised: the running time and end call. */
export function CallHeaderControl({ call }: { call: CallView }) {
  const now = useTicking(true);
  const status = callStatus(call, now);
  const transcribing = transcribeOn(call.transcribe);
  return (
    <div className="call-header-control" role="group" aria-label={t("calls.a11yCallWith", { name: call.title })} data-component="CallPill">
      <button type="button" className="call-header-time" onClick={restoreCall}
        aria-label={transcribing ? t("calls.a11yReturnTranscribed", { status }) : t("calls.a11yReturn", { status })} data-component="CallPill">
        <span className={["call-pill-dot", transcribing ? "call-transcribe-dot" : ""].filter(Boolean).join(" ")} aria-hidden="true" />

        <span role="timer">{status}</span>
      </button>
      <button type="button" className="call-header-end" onClick={() => void hangUp()} aria-label={t("calls.endCall")} data-component="CallPill">
        <CallIcon name="hangup" size={20} />
      </button>
    </div>
  );
}
