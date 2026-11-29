/**
 * The call layer (docs/specs/calls.md): the full-screen call view, the incoming call sheet and
 * the floating picture-in-picture tile when minimised. Presentation only: the props carry the
 * call and the actions, so previews and the app share it. The Apple app mirrors it in
 * `CallScreen.swift`.
 */
import { useEffect, useRef, useState } from "react";
import CallIcon from "./CallIcons";
import { callStatus, codeLabel, type CallView } from "#lib/calls/state";
import "./CallScreen.css";

export interface CallScreenProps {
  call: CallView;
  minimized: boolean;
  avatar: string;
  onAccept(): void;
  onDecline(): void;
  onHangUp(): void;
  onToggleMute(): void;
  onMinimize(): void;
  onRestore(): void;
  onDismiss(): void;
  /** Fixed time for previews and screenshots (ms); live calls tick every second. */
  now?: number;
}

function useNow(fixed: number | undefined, running: boolean) {
  const [now, setNow] = useState(() => fixed ?? Date.now());
  useEffect(() => {
    if (fixed !== undefined || !running) return;
    const timer = setInterval(() => setNow(Date.now()), 1000);
    return () => clearInterval(timer);
  }, [fixed, running]);
  return fixed ?? now;
}

export default function CallScreen(props: CallScreenProps) {
  const { call, minimized, avatar } = props;
  const now = useNow(props.now, call.phase === "active");
  const status = callStatus(call, now);
  const accept = useRef<HTMLButtonElement>(null);
  const hangup = useRef<HTMLButtonElement>(null);

  useEffect(() => {
    if (minimized) return;
    (call.phase === "incoming" ? accept.current : hangup.current)?.focus();
  }, [call.phase === "incoming", minimized]);

  if (call.phase === "incoming") {
    return (
      <div className="call-incoming-backdrop" data-component="CallScreen">
        <section className="call-incoming" role="alertdialog" aria-modal="true" aria-labelledby="call-incoming-title" aria-describedby="call-incoming-kind" data-component="CallScreen">
          <img className="call-avatar call-pulse" src={avatar} alt="" />
          <h2 id="call-incoming-title">{call.title}</h2>
          <p id="call-incoming-kind" className="call-kind"><CallIcon name="lock" size={16} /> End-to-end encrypted voice call</p>
          <div className="call-incoming-actions">
            <button type="button" className="call-round decline" onClick={props.onDecline} aria-label={`Decline call from ${call.title}`}>
              <CallIcon name="hangup" size={30} />
              <span>Decline</span>
            </button>
            <button ref={accept} type="button" className="call-round accept" onClick={props.onAccept} aria-label={`Accept call from ${call.title}`}>
              <CallIcon name="phone" size={28} />
              <span>Accept</span>
            </button>
          </div>
        </section>
      </div>
    );
  }

  if (minimized) {
    return (
      <div className="call-pip" role="group" aria-label={`Call with ${call.title}`} data-component="CallScreen">
        <button type="button" className="call-pip-open" onClick={props.onRestore} aria-label={`Return to call with ${call.title}, ${status}`}>
          <img className="call-pip-avatar" src={avatar} alt="" />
          <span className="call-pip-text">
            <strong>{call.title}</strong>
            <small>{call.muted ? `Muted · ${status}` : status}</small>
          </span>
        </button>
        {call.phase !== "ended" ? (
          <>
            <button type="button" className={["call-pip-button", call.muted ? "on" : ""].filter(Boolean).join(" ")} onClick={props.onToggleMute} aria-pressed={call.muted} aria-label={call.muted ? "Unmute" : "Mute"}>
              <CallIcon name={call.muted ? "micOff" : "mic"} size={20} />
            </button>
            <button type="button" className="call-pip-button hangup" onClick={props.onHangUp} aria-label="End call">
              <CallIcon name="hangup" size={22} />
            </button>
          </>
        ) : null}
      </div>
    );
  }

  const ended = call.phase === "ended";
  return (
    <section className={["call-screen", ended ? "ended" : ""].filter(Boolean).join(" ")} role="dialog" aria-modal="true" aria-label={`Call with ${call.title}`} data-component="CallScreen">
      <header className="call-top">
        {!ended ? (
          <button type="button" className="call-minimize" onClick={props.onMinimize} aria-label="Minimise call">
            <CallIcon name="minimize" size={26} />
          </button>
        ) : <span />}
        <p className="call-kind"><CallIcon name="lock" size={16} /> End-to-end encrypted</p>
        <span />
      </header>
      <div className="call-person">
        <img className={["call-avatar", call.phase === "calling" || call.phase === "ringing" ? "call-pulse" : ""].filter(Boolean).join(" ")} src={avatar} alt="" />
        <h2>{call.title}</h2>
        <p className="call-status" role="status" aria-live={call.phase === "active" ? "off" : "polite"}>
          {status}
        </p>
        {call.phase === "active" && call.relayed ? (
          <p className="call-relay"><CallIcon name="relay" size={16} /> Relayed · your IP address is hidden</p>
        ) : null}
      </div>
      {call.code && !ended ? (
        <div className="call-code" role="group" aria-label={codeLabel(call.code)}>
          <p className="call-code-emoji" aria-hidden="true">{call.code.emoji.map((e, i) => <span key={i}>{e}</span>)}</p>
          <p className="call-code-text">Compare these with {call.title}. If they match, nobody else can listen in.</p>
        </div>
      ) : <div className="call-code-space" />}
      <div className="call-controls">
        {ended ? (
          <button type="button" className="call-round neutral" onClick={props.onDismiss} aria-label="Close">
            <span className="call-close-x" aria-hidden="true">×</span>
            <span>Close</span>
          </button>
        ) : (
          <>
            <button type="button" className={["call-round", "toggle", call.muted ? "on" : ""].filter(Boolean).join(" ")} onClick={props.onToggleMute} aria-pressed={call.muted} aria-label={call.muted ? "Unmute" : "Mute"}>
              <CallIcon name={call.muted ? "micOff" : "mic"} size={28} />
              <span>{call.muted ? "Unmute" : "Mute"}</span>
            </button>
            <button ref={hangup} type="button" className="call-round decline" onClick={props.onHangUp} aria-label="End call">
              <CallIcon name="hangup" size={30} />
              <span>End</span>
            </button>
          </>
        )}
      </div>
    </section>
  );
}
