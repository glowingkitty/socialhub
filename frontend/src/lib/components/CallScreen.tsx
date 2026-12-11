/**
 * The call layer (docs/specs/calls.md): the full-screen call view (voice or video, with the shared
 * screen at full size) and the incoming call sheet. Minimised calls show in the chat header's
 * compact control (CallHeaderControl) and, elsewhere, the top pill (CallPill). The security code
 * is hidden until "Verify encryption" in the call's ••• menu (owner, 30 Nov 2026). Presentation only:
 * the props carry the call and the actions, so previews and the app share it. Apple:
 * `CallViews.swift`.
 */
import { useEffect, useRef, useState } from "react";
import CallIcon from "./CallIcons";
import { CallVideo, ZoomableScreen } from "./CallVideo";
import { callStatus, codeLabel, type CallView } from "#lib/calls/state";
import { encryptionLabel, encryptionSentence } from "#lib/encryption-label";
import { APP_URL, TRANSCRIBE_TEXT, toggleAction, transcribeOn, transcribeStatusText } from "#lib/calls/transcribe";
import "./CallScreen.css";
import "./CallTranscribe.css";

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
  /** Call transcription: the toggle and the consent prompt (docs/specs/voice-transcription.md D). */
  onTranscribe?(action: "toggle" | "allow" | "decline"): void;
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

export function RoundButton({ label, icon, onClick, tone, pressed, buttonRef, text }: {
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
  const more = useRef<HTMLButtonElement>(null);
  const menuItem = useRef<HTMLButtonElement>(null);
  const done = useRef<HTMLButtonElement>(null);
  /** The ••• menu and the "Verify encryption" panel (the security code, hidden by default). */
  const [menu, setMenu] = useState(false);
  const [verify, setVerify] = useState(false);
  /** The greyed-out Transcribe toggle was tapped: the note says why and links to the app. */
  const [explain, setExplain] = useState(false);
  useEffect(() => {
    (call.phase === "incoming" ? accept.current : hangup.current)?.focus();
  }, [call.phase === "incoming"]);
  useEffect(() => { if (menu) menuItem.current?.focus(); }, [menu]);
  useEffect(() => { if (verify) done.current?.focus(); }, [verify]);
  useEffect(() => {
    if (!menu && !verify) return;
    const close = (event: KeyboardEvent) => {
      if (event.key !== "Escape") return;
      event.stopPropagation();
      setMenu(false);
      setVerify(false);
      more.current?.focus();
    };
    const outside = (event: PointerEvent) => {
      if (menu && !(event.target as Element).closest?.(".call-menu-wrap")) setMenu(false);
    };
    document.addEventListener("keydown", close, true);
    document.addEventListener("pointerdown", outside);
    return () => {
      document.removeEventListener("keydown", close, true);
      document.removeEventListener("pointerdown", outside);
    };
  }, [menu, verify]);

  if (call.phase === "incoming") {
    const video = call.media === "video";
    return (
      <div className="call-incoming-backdrop" data-component="CallScreen">
        <section className="call-incoming" role="alertdialog" aria-modal="true" aria-labelledby="call-incoming-title" aria-describedby="call-incoming-kind" data-component="CallScreen">
          <img className="call-avatar call-pulse" src={avatar} alt="" />
          <h2 id="call-incoming-title">{call.title}</h2>
          <p id="call-incoming-kind" className="call-kind" data-encryption={call.postQuantum ? "post-quantum" : "classical"}><CallIcon name="lock" size={16} /> {encryptionLabel(call.postQuantum)} {video ? "video" : "voice"} call</p>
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
  const t = active ? call.transcribe : undefined;
  const transcribeText = t ? transcribeStatusText(t, call.me ?? "", (p) => (p === call.me ? "You" : call.title)) : null;
  const transcribeAction = t ? toggleAction(t, !!call.canTranscribe) : null;
  const transcribeLive = transcribeOn(t);
  // The note belongs to the greyed-out toggle: it closes once the toggle does something here.
  if (explain && transcribeAction) setExplain(false);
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
        <p className="call-kind" data-encryption={call.postQuantum ? "post-quantum" : "classical"} aria-label={encryptionSentence("call", call.postQuantum)}><CallIcon name="lock" size={16} /> {encryptionLabel(call.postQuantum)}</p>
        {!ended && call.code ? (
          <div className="call-menu-wrap">
            <button ref={more} type="button" className="call-minimize call-more" aria-label="Call options" aria-haspopup="menu" aria-expanded={menu}
              onClick={() => setMenu((open) => !open)} data-component="CallScreen">
              <CallIcon name="more" size={24} />
            </button>
            {menu ? (
              <div className="call-menu" role="menu" aria-label="Call options" data-component="CallScreen">
                <button ref={menuItem} type="button" role="menuitem" data-component="CallScreen"
                  onClick={() => { setMenu(false); setVerify(true); }}>
                  <CallIcon name="lock" size={18} /> Verify encryption
                </button>
              </div>
            ) : null}
          </div>
        ) : <span />}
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
      {verify && call.code && !ended ? (
        <div className={["call-code", "call-verify", videoLayout ? "compact" : ""].filter(Boolean).join(" ")} role="group"
          aria-label={codeLabel(call.code)} data-component="CallScreen">
          <p className="call-verify-title" aria-hidden="true">Verify encryption</p>
          <p className="call-code-text" data-encryption={call.postQuantum ? "post-quantum" : "classical"}>{encryptionSentence("call", call.postQuantum)}</p>
          <p className="call-code-emoji" aria-hidden="true">{call.code.emoji.map((e, i) => <span key={i}>{e}</span>)}</p>
          <p className="call-code-text">Compare these with {call.title}: if you both see the same four, nobody else can listen in.</p>
          <button ref={done} type="button" className="call-text-button" onClick={() => { setVerify(false); more.current?.focus(); }} data-component="CallScreen">
            Done
          </button>
        </div>
      ) : <div className="call-code-space" />}
      {t?.status === "asked" ? (
        <div className="call-transcribe-prompt" role="alertdialog" aria-modal="false" aria-labelledby="call-transcribe-title"
          aria-describedby="call-transcribe-detail" data-component="CallScreen">
          <p id="call-transcribe-title" className="call-transcribe-title">{TRANSCRIBE_TEXT.prompt}</p>
          <p id="call-transcribe-detail" className="call-transcribe-detail">{transcribeText}</p>
          <div className="call-transcribe-actions">
            <button type="button" className="call-transcribe-answer" onClick={() => props.onTranscribe?.("decline")} data-component="CallScreen">
              {TRANSCRIBE_TEXT.decline}
            </button>
            <button type="button" className="call-transcribe-answer allow" onClick={() => props.onTranscribe?.("allow")} data-component="CallScreen">
              {TRANSCRIBE_TEXT.allow}
            </button>
          </div>
        </div>
      ) : transcribeText ? (
        <p className={["call-transcribe-status", transcribeLive ? "live" : ""].filter(Boolean).join(" ")} role="status" data-component="CallScreen">
          {transcribeLive ? <span className="call-transcribe-dot" aria-hidden="true" /> : null}
          {transcribeText}
        </p>
      ) : null}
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
            {t ? (
              <button type="button" data-component="CallScreen"
                className={["call-round", "call-transcribe", transcribeLive ? "live" : "", t.status === "asking" || t.status === "asked" ? "pending" : "", transcribeAction ? "" : "unavailable"].filter(Boolean).join(" ")}
                aria-pressed={transcribeLive || t.status === "asking"}
                aria-expanded={transcribeAction ? undefined : explain}
                aria-controls={transcribeAction ? undefined : "call-transcribe-note"}
                aria-label={transcribeLive ? "Stop transcription" : t.status === "asking" ? "Cancel the transcription request"
                  : t.status === "asked" ? "Decline transcription" : transcribeAction ? "Transcribe this call" : TRANSCRIBE_TEXT.unavailableLabel}
                onClick={() => { if (transcribeAction) props.onTranscribe?.("toggle"); else setExplain((v) => !v); }}>
                <CallIcon name="transcribe" size={26} />
                <span>{transcribeLive ? "Transcribing" : TRANSCRIBE_TEXT.label}</span>
              </button>
            ) : null}
            <RoundButton buttonRef={hangup} label="End call" icon="hangup" tone="decline" text="End" onClick={props.onHangUp} />
          </>
        )}
      </div>
      {!ended && call.videoAllowed && props.screenShare === "mobile" ? (
        <p className="call-note">Screen sharing works from a computer.</p>
      ) : null}
      {t && !transcribeAction && explain ? (
        <p className="call-note call-transcribe-unavailable" id="call-transcribe-note" role="status" data-component="CallScreen">
          {TRANSCRIBE_TEXT.unavailableBefore}{" "}
          <a href={APP_URL} target="_blank" rel="noopener noreferrer">{TRANSCRIBE_TEXT.getApp}</a>{" "}
          {TRANSCRIBE_TEXT.unavailableAfter}
          <br />
          {TRANSCRIBE_TEXT.canStillAllow}
        </p>
      ) : null}

    </section>
  );
}
