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
import { LEAVE_MESSAGE_AFTER_MS, leaveMessageOffer, type LeaveMessageKind } from "#lib/calls/leave-message";
import { t, tRich } from "#lib/i18n";
import { encryptionLabel, encryptionSentence } from "#lib/encryption-label";
import { APP_URL, toggleAction, transcribeOn, transcribeStatusText } from "#lib/calls/transcribe";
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
  /** "Leave a voice message" / "Record a video message" on an unanswered outgoing call. */
  onLeaveMessage?(): void;
  /** Previews: the leave-a-message button to show (live calls work it out themselves). */
  leaveMessage?: LeaveMessageKind | null;
  /** Fixed time for previews and screenshots (ms); live calls tick every second. */
  now?: number;
}

/** The leave-a-message button for this call now; re-renders when the 5 seconds are up. */
export function useLeaveMessage(call: CallView, fixed: LeaveMessageKind | null | undefined) {
  const [, setTick] = useState(0);
  const waiting = call.direction === "outgoing" && call.phase !== "ended" && call.phase !== "incoming";
  useEffect(() => {
    if (fixed !== undefined || !waiting) return;
    const timer = setTimeout(() => setTick((n) => n + 1), LEAVE_MESSAGE_AFTER_MS + 50);
    return () => clearTimeout(timer);
  }, [call.id, waiting, fixed]);
  return fixed !== undefined ? fixed : leaveMessageOffer(call, Date.now());
}

/** The button itself (one-to-one and group call screens). */
export function LeaveMessageButton({ kind, onClick }: { kind: LeaveMessageKind; onClick(): void }) {
  return (
    <button type="button" className="call-leave-message" onClick={onClick} data-component="CallScreen" data-kind={kind}>
      <CallIcon name={kind === "video" ? "video" : "mic"} />
      <span>{kind === "video" ? t("calls.recordVideoMessage") : t("calls.leaveVoiceMessage")}</span>
    </button>
  );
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
  const offer = useLeaveMessage(call, props.leaveMessage);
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
          <p id="call-incoming-kind" className="call-kind" data-encryption={call.postQuantum ? "post-quantum" : "classical"}><CallIcon name="lock" size={16} /> {video
            ? call.postQuantum ? t("calls.incomingKindVideoPq") : t("calls.incomingKindVideo")
            : call.postQuantum ? t("calls.incomingKindVoicePq") : t("calls.incomingKindVoice")}</p>
          <div className="call-incoming-actions">
            <RoundButton label={t("calls.a11yDeclineFrom", { name: call.title })} icon="hangup" tone="decline" text={t("calls.decline")} onClick={props.onDecline} />
            <RoundButton buttonRef={accept} label={video ? t("calls.a11yAcceptVideoFrom", { name: call.title }) : t("calls.a11yAcceptFrom", { name: call.title })} icon={video ? "video" : "phone"} tone="accept" text={t("calls.accept")} onClick={() => props.onAccept(true)} />
          </div>
          {video ? (
            <button type="button" className="call-text-button" onClick={() => props.onAccept(false)} data-component="CallScreen">
              {t("calls.answerWithoutVideo")}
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
  const tx = active ? call.transcribe : undefined;
  const transcribeText = tx ? transcribeStatusText(tx, call.me ?? "", (p) => (p === call.me ? t("calls.you") : call.title)) : null;
  const transcribeAction = tx ? toggleAction(tx, !!call.canTranscribe) : null;
  const transcribeLive = transcribeOn(tx);
  // The note belongs to the greyed-out toggle: it closes once the toggle does something here.
  if (explain && transcribeAction) setExplain(false);
  return (
    <section className={["call-screen", ended ? "ended" : "", videoLayout ? "video" : ""].filter(Boolean).join(" ")} role="dialog" aria-modal="true"
      aria-label={t("calls.a11yCallWith", { name: call.title })} data-component="CallScreen">
      {videoLayout ? (
        <div className="call-stage" aria-hidden={remoteScreen ? undefined : true}>
          {remoteScreen ? (
            <ZoomableScreen stream={call.streams.screen} title={call.title} />
          ) : remoteCamera ? (
            <CallVideo stream={call.streams.camera} className="call-remote" label={t("calls.a11yRemoteCamera", { name: call.title })} />
          ) : (
            <img className="call-stage-avatar" src={avatar} alt="" />
          )}
          {remoteScreen && remoteCamera ? <CallVideo stream={call.streams.camera} className="call-remote-tile" label={t("calls.a11yRemoteCamera", { name: call.title })} /> : null}
        </div>
      ) : null}
      <header className="call-top">
        {!ended ? (
          <button type="button" className="call-minimize" onClick={props.onMinimize} aria-label={t("calls.a11yMinimize")} data-component="CallScreen">
            <CallIcon name="minimize" size={26} />
          </button>
        ) : <span />}
        <p className="call-kind" data-encryption={call.postQuantum ? "post-quantum" : "classical"} aria-label={encryptionSentence("call", call.postQuantum)}><CallIcon name="lock" size={16} /> {encryptionLabel(call.postQuantum)}</p>
        {!ended && call.code ? (
          <div className="call-menu-wrap">
            <button ref={more} type="button" className="call-minimize call-more" aria-label={t("calls.a11yOptions")} aria-haspopup="menu" aria-expanded={menu}
              onClick={() => setMenu((open) => !open)} data-component="CallScreen">
              <CallIcon name="more" size={24} />
            </button>
            {menu ? (
              <div className="call-menu" role="menu" aria-label={t("calls.a11yOptions")} data-component="CallScreen">
                <button ref={menuItem} type="button" role="menuitem" data-component="CallScreen"
                  onClick={() => { setMenu(false); setVerify(true); }}>
                  <CallIcon name="lock" size={18} /> {t("calls.verifyEncryption")}
                </button>
              </div>
            ) : null}
          </div>
        ) : <span />}
      </header>
      {call.screen && !ended ? (
        <div className="call-sharing" role="status" data-component="CallScreen">
          <span className="call-sharing-dot" aria-hidden="true" />
          {t("calls.sharingScreen")}
          <button type="button" onClick={props.onToggleScreen} data-component="CallScreen">{t("calls.stopSharing")}</button>
        </div>
      ) : null}
      <div className={["call-person", videoLayout ? "compact" : ""].filter(Boolean).join(" ")}>
        {!videoLayout ? (
          <img className={["call-avatar", call.phase === "calling" || call.phase === "ringing" ? "call-pulse" : ""].filter(Boolean).join(" ")} src={avatar} alt="" />
        ) : null}
        <h2>{call.title}</h2>
        <p className="call-status" role="status" aria-live={active ? "off" : "polite"}>
          {call.remoteMuted && active ? t("calls.statusMuted", { status }) : status}
        </p>
        {active && call.relayed ? (
          <p className="call-relay"><CallIcon name="relay" size={16} /> {t("calls.relayed")}</p>
        ) : null}
      </div>
      {call.camera && call.streams.local && !ended ? (
        <CallVideo stream={call.streams.local} mirrored={call.facing === "user"} className="call-preview" label={t("calls.a11yYourCamera")} />
      ) : null}
      {verify && call.code && !ended ? (
        <div className={["call-code", "call-verify", videoLayout ? "compact" : ""].filter(Boolean).join(" ")} role="group"
          aria-label={codeLabel(call.code)} data-component="CallScreen">
          <p className="call-verify-title" aria-hidden="true">{t("calls.verifyEncryption")}</p>
          <p className="call-code-text" data-encryption={call.postQuantum ? "post-quantum" : "classical"}>{encryptionSentence("call", call.postQuantum)}</p>
          <p className="call-code-emoji" aria-hidden="true">{call.code.emoji.map((e, i) => <span key={i}>{e}</span>)}</p>
          <p className="call-code-text">{t("calls.verifyCompare", { name: call.title })}</p>
          <button ref={done} type="button" className="call-text-button" onClick={() => { setVerify(false); more.current?.focus(); }} data-component="CallScreen">
            {t("common.done")}
          </button>
        </div>
      ) : <div className="call-code-space" />}
      {tx?.status === "asked" ? (
        <div className="call-transcribe-prompt" role="alertdialog" aria-modal="false" aria-labelledby="call-transcribe-title"
          aria-describedby="call-transcribe-detail" data-component="CallScreen">
          <p id="call-transcribe-title" className="call-transcribe-title">{t("calls.transcribePrompt")}</p>
          <p id="call-transcribe-detail" className="call-transcribe-detail">{transcribeText}</p>
          <div className="call-transcribe-actions">
            <button type="button" className="call-transcribe-answer" onClick={() => props.onTranscribe?.("decline")} data-component="CallScreen">
              {t("calls.decline")}
            </button>
            <button type="button" className="call-transcribe-answer allow" onClick={() => props.onTranscribe?.("allow")} data-component="CallScreen">
              {t("calls.transcribeAllow")}
            </button>
          </div>
        </div>
      ) : transcribeText ? (
        <p className={["call-transcribe-status", transcribeLive ? "live" : ""].filter(Boolean).join(" ")} role="status" data-component="CallScreen">
          {transcribeLive ? <span className="call-transcribe-dot" aria-hidden="true" /> : null}
          {transcribeText}
        </p>
      ) : null}
      {offer && props.onLeaveMessage ? <LeaveMessageButton kind={offer} onClick={props.onLeaveMessage} /> : null}
      <div className="call-controls">
        {ended ? (
          <button type="button" className="call-round neutral" onClick={props.onDismiss} aria-label={t("common.close")} data-component="CallScreen">
            <span className="call-close-x" aria-hidden="true">×</span>
            <span>{t("common.close")}</span>
          </button>
        ) : (
          <>
            <RoundButton label={call.muted ? t("calls.unmute") : t("calls.mute")} icon={call.muted ? "micOff" : "mic"} tone={call.muted ? "on" : undefined}
              pressed={call.muted} text={call.muted ? t("calls.unmute") : t("calls.mute")} onClick={props.onToggleMute} />
            {call.videoAllowed ? (
              <RoundButton label={call.camera ? t("calls.a11yCameraOff") : t("calls.a11yCameraOn")} icon={call.camera ? "video" : "videoOff"}
                tone={call.camera ? undefined : "on"} pressed={call.camera} text={t("calls.camera")} onClick={props.onToggleCamera} />
            ) : null}
            {call.camera && call.canSwitch ? (
              <RoundButton label={t("calls.a11ySwitchCamera")} icon="flip" text={t("calls.flip")} onClick={props.onSwitchCamera} />
            ) : null}
            {call.videoAllowed && active && props.screenShare === "yes" ? (
              <RoundButton label={call.screen ? t("calls.a11yStopScreen") : t("calls.a11yShareScreen")} icon="screen" tone={call.screen ? "on" : undefined}
                pressed={call.screen} text={t("calls.shareScreen")} onClick={props.onToggleScreen} />
            ) : null}
            {tx ? (
              <button type="button" data-component="CallScreen"
                className={["call-round", "call-transcribe", transcribeLive ? "live" : "", tx.status === "asking" || tx.status === "asked" ? "pending" : "", transcribeAction ? "" : "unavailable"].filter(Boolean).join(" ")}
                aria-pressed={transcribeLive || tx.status === "asking"}
                aria-expanded={transcribeAction ? undefined : explain}
                aria-controls={transcribeAction ? undefined : "call-transcribe-note"}
                aria-label={transcribeLive ? t("calls.a11yStopTranscription") : tx.status === "asking" ? t("calls.a11yCancelTranscription")
                  : tx.status === "asked" ? t("calls.a11yDeclineTranscription") : transcribeAction ? t("calls.a11yTranscribeCall") : t("calls.a11yTranscribeUnavailable")}
                onClick={() => { if (transcribeAction) props.onTranscribe?.("toggle"); else setExplain((v) => !v); }}>
                <CallIcon name="transcribe" size={26} />
                <span>{transcribeLive ? t("calls.transcribing") : t("calls.transcribe")}</span>
              </button>
            ) : null}
            <RoundButton buttonRef={hangup} label={t("calls.endCall")} icon="hangup" tone="decline" text={t("calls.endShort")} onClick={props.onHangUp} />
          </>
        )}
      </div>
      {!ended && call.videoAllowed && props.screenShare === "mobile" ? (
        <p className="call-note">{t("calls.screenShareComputer")}</p>
      ) : null}
      {tx && !transcribeAction && explain ? (
        <p className="call-note call-transcribe-unavailable" id="call-transcribe-note" role="status" data-component="CallScreen">
          {tRich("calls.transcribeUnavailable", { link: (chunks) => <a href={APP_URL} target="_blank" rel="noopener noreferrer">{chunks}</a> })}
          <br />
          {t("calls.transcribeCanStillAllow")}
        </p>
      ) : null}

    </section>
  );
}
