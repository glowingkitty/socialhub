/**
 * Ongoing call indicators (docs/specs/calls.md "While a call runs"), for a minimised call:
 * - `CallPill`: everywhere except the call's chat, a pill centred at the top of the screen
 *   (between ••• and the share and profile buttons) with a pulsing dot and the running time.
 *   Tapping it opens the chat with the call. Below the voice recording pill when both show.
 * - `CallHeaderControl`: inside the call's chat, the call button becomes a round green button
 *   with a pulsing ring and the running time below it (back to the full-screen call).
 * Apple: `CallPillView`, `CallHeaderControl` in `CallViews.swift`.
 */
import { useEffect, useState } from "react";
import { t } from "#lib/i18n";
import { useStore } from "#lib/store";
import { useVoice } from "#lib/voice-session";
import { openPanel } from "#lib/panels";
import { calls, callStatus, restoreCall, type CallView } from "#lib/calls/state";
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

/**
 * In the call's chat header while minimised (owner, 13 Dec 2026): one round green button in the
 * call button's place and size, with a pulsing ring and the running time just below it; it
 * returns to the full-screen call. No end button here: the call screen (and CallKit, the lock
 * screen, PiP) end the call. The same in group chats and communities.
 */
export function CallHeaderControl({ call }: { call: CallView }) {
  const now = useTicking(true);
  const status = callStatus(call, now);
  const transcribing = transcribeOn(call.transcribe);
  return (
    <span className="call-header-control" role="group" aria-label={t("calls.a11yCallWith", { name: call.title })} data-component="CallPill">
      <button type="button" className="call-header-return" onClick={restoreCall} data-testid="call-header-return"
        aria-label={transcribing ? t("calls.a11yReturnTranscribed", { status }) : t("calls.a11yReturn", { status })} data-component="CallPill">
        <span className={["call-header-ring", transcribing ? "transcribing" : ""].filter(Boolean).join(" ")} aria-hidden="true" />
        <CallIcon name={call.media === "video" ? "video" : "phone"} size={20} />
      </button>
      <span className="call-header-timer" role="timer" data-component="CallPill">{status}</span>
    </span>
  );
}
