/**
 * The call layer (docs/specs/calls.md): the full-screen call view (voice or video, with the shared
 * screen at full size) and the incoming call sheet. Minimised calls show in the chat header's
 * compact control (CallHeaderControl) and, elsewhere, the top pill (CallPill). Presentation only:
 * the props carry the call and the actions, so previews and the app share it. Apple:
 * `CallViews.swift`.
 */
import { useEffect, useRef, useState } from "react";
import CallIcon from "./CallIcons";
import { CallVideo, ZoomableScreen } from "./CallVideo";
import { callStatus, codeLabel, type CallView } from "#lib/calls/state";
import "./CallScreen.css";

export interface CallScreenProps {
  call: CallView;
  avatar: string;
  /** Screen sharing on this device: `yes`, `mobile` (hidden with a note) or `no`. */
  screenShare: "yes" | "mobile" | "no";
  onAccept(video: boolean): void;
  onDecline(): void;
  onHangUp(): void;
  onToggleMute(): void;
  onToggleCamera(): void;
  onSwitchCamera(): void;
  onToggleScreen(): void;
  onMinimize(): void;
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

function RoundButton({ label, icon, onClick, tone, pressed, buttonRef, text }: {
  label: string; icon: Parameters<typeof CallIcon>[0]["name"]; onClick(): void; tone?: "decline" | "accept" | "on";
  pressed?: boolean; buttonRef?: React.Ref<HTMLButtonElement>; text: string;
}) {
  return (
    <button ref={buttonRef} type="button" className={["call-round", tone ?? ""].filter(Boolean).join(" ")} onClick={onClick}
      aria-label={label} aria-pressed={pressed} data-component="CallScreen">
      <CallIcon name={icon} size={tone === "decline" ? 30 : 26} />
      <span>{text}</span>
    </button>
  );
}

export default function CallScreen(props: CallScreenProps) {
  const { call, avatar } = props;
  const now = useNow(props.now, call.phase === "active");
  const status = callStatus(call, now);
  const accept = useRef<HTMLButtonElement>(null);
  const hangup = useRef<HTMLButtonElement>(null);
  useEffect(() => {
    (call.phase === "incoming" ? accept.current : hangup.current)?.focus();
  }, [call.phase === "incoming"]);

  if (call.phase === "incoming") {
    const video = call.media === "video";
    return (
      <div className="call-incoming-backdrop" data-component="CallScreen">
        <section className="call-incoming" role="alertdialog" aria-modal="true" aria-labelledby="call-incoming-title" aria-describedby="call-incoming-kind" data-component="CallScreen">
          <img className="call-avatar call-pulse" src={avatar} alt="" />
          <h2 id="call-incoming-title">{call.title}</h2>
          <p id="call-incoming-kind" className="call-kind"><CallIcon name="lock" size={16} /> End-to-end encrypted {video ? "video" : "voice"} call</p>
          <div className="call-incoming-actions">
            <RoundButton label={`Decline call from ${call.title}`} icon="hangup" tone="decline" text="Decline" onClick={props.onDecline} />
            <RoundButton buttonRef={accept} label={`Accept ${video ? "video " : ""}call from ${call.title}`} icon={video ? "video" : "phone"} tone="accept" text="Accept" onClick={() => props.onAccept(true)} />
          </div>
          {video ? (
            <button type="button" className="call-text-button" onClick={() => props.onAccept(false)} data-component="CallScreen">
              Answer without video
            </button>
          ) : null}
        </section>
      </div>
    );
  }

  const ended = call.phase === "ended";
  const remoteScreen = call.remoteScreen && call.streams.screen && !ended;
  const remoteCamera = call.remoteCamera && call.streams.camera && !ended;
  const videoLayout = !!(remoteScreen || remoteCamera || (call.camera && call.streams.local));
  const active = call.phase === "active";
  return (
    <section className={["call-screen", ended ? "ended" : "", videoLayout ? "video" : ""].filter(Boolean).join(" ")} role="dialog" aria-modal="true"
      aria-label={`Call with ${call.title}`} data-component="CallScreen">
      {videoLayout ? (
        <div className="call-stage" aria-hidden={remoteScreen ? undefined : true}>
          {remoteScreen ? (
            <ZoomableScreen stream={call.streams.screen} title={call.title} />
          ) : remoteCamera ? (
            <CallVideo stream={call.streams.camera} className="call-remote" label={`${call.title}’s camera`} />
          ) : (
            <img className="call-stage-avatar" src={avatar} alt="" />
          )}
          {remoteScreen && remoteCamera ? <CallVideo stream={call.streams.camera} className="call-remote-tile" label={`${call.title}’s camera`} /> : null}
        </div>
      ) : null}
      <header className="call-top">
        {!ended ? (
          <button type="button" className="call-minimize" onClick={props.onMinimize} aria-label="Minimise call" data-component="CallScreen">
            <CallIcon name="minimize" size={26} />
          </button>
        ) : <span />}
        <p className="call-kind"><CallIcon name="lock" size={16} /> End-to-end encrypted</p>
        <span />
      </header>
      {call.screen && !ended ? (
        <div className="call-sharing" role="status" data-component="CallScreen">
          <span className="call-sharing-dot" aria-hidden="true" />
          You are sharing your screen
          <button type="button" onClick={props.onToggleScreen} data-component="CallScreen">Stop sharing</button>
        </div>
      ) : null}
      <div className={["call-person", videoLayout ? "compact" : ""].filter(Boolean).join(" ")}>
        {!videoLayout ? (
          <img className={["call-avatar", call.phase === "calling" || call.phase === "ringing" ? "call-pulse" : ""].filter(Boolean).join(" ")} src={avatar} alt="" />
        ) : null}
        <h2>{call.title}</h2>
        <p className="call-status" role="status" aria-live={active ? "off" : "polite"}>
          {call.remoteMuted && active ? `${status} · muted` : status}
        </p>
        {active && call.relayed ? (
          <p className="call-relay"><CallIcon name="relay" size={16} /> Relayed · your IP address is hidden</p>
        ) : null}
      </div>
      {call.camera && call.streams.local && !ended ? (
        <CallVideo stream={call.streams.local} mirrored={call.facing === "user"} className="call-preview" label="Your camera" />
      ) : null}
      {call.code && !ended ? (
        <div className={["call-code", videoLayout ? "compact" : ""].filter(Boolean).join(" ")} role="group" aria-label={codeLabel(call.code)}>
          <p className="call-code-emoji" aria-hidden="true">{call.code.emoji.map((e, i) => <span key={i}>{e}</span>)}</p>
          {!videoLayout ? <p className="call-code-text">Compare these with {call.title}. If they match, nobody else can listen in.</p> : null}
        </div>
      ) : <div className="call-code-space" />}
      <div className="call-controls">
        {ended ? (
          <button type="button" className="call-round neutral" onClick={props.onDismiss} aria-label="Close" data-component="CallScreen">
            <span className="call-close-x" aria-hidden="true">×</span>
            <span>Close</span>
          </button>
        ) : (
          <>
            <RoundButton label={call.muted ? "Unmute" : "Mute"} icon={call.muted ? "micOff" : "mic"} tone={call.muted ? "on" : undefined}
              pressed={call.muted} text={call.muted ? "Unmute" : "Mute"} onClick={props.onToggleMute} />
            {call.videoAllowed ? (
              <RoundButton label={call.camera ? "Turn camera off" : "Turn camera on"} icon={call.camera ? "video" : "videoOff"}
                tone={call.camera ? undefined : "on"} pressed={call.camera} text="Camera" onClick={props.onToggleCamera} />
            ) : null}
            {call.camera && call.canSwitch ? (
              <RoundButton label="Switch camera" icon="flip" text="Flip" onClick={props.onSwitchCamera} />
            ) : null}
            {call.videoAllowed && active && props.screenShare === "yes" ? (
              <RoundButton label={call.screen ? "Stop sharing your screen" : "Share your screen"} icon="screen" tone={call.screen ? "on" : undefined}
                pressed={call.screen} text="Share" onClick={props.onToggleScreen} />
            ) : null}
            <RoundButton buttonRef={hangup} label="End call" icon="hangup" tone="decline" text="End" onClick={props.onHangUp} />
          </>
        )}
      </div>
      {!ended && call.videoAllowed && props.screenShare === "mobile" ? (
        <p className="call-note">Screen sharing works from a computer.</p>
      ) : null}
      {!ended && !call.videoAllowed && call.phase !== "calling" ? (
        <p className="call-note">Calls with guests are voice only.</p>
      ) : null}
    </section>
  );
}
