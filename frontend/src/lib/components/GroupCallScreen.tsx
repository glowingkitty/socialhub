/**
 * Group calls (docs/specs/calls.md "Group calls"): the incoming sheet ("Lena is calling the
 * group", Join, Join with camera off, or Join with audio when the video seats are full) and the
 * call view, a grid with a tile per person (camera or picture, name, muted, connecting, a ring
 * while they speak). Up to 3 people share video and up to 6 are in a call; the others are
 * audio only and see pictures. Presentation only: props carry the call and actions, so previews
 * and the app share it. Apple: `GroupCallViews.swift`.
 */
import { TranscribeNote, TranscribePanel, TranscribeToggle, transcribeUI } from "./CallTranscribeUI";
import { t } from "#lib/i18n";
import { formatList } from "#lib/i18n/format";
import { useEffect, useRef, useState } from "react";
import CallIcon from "./CallIcons";
import { CallVideo } from "./CallVideo";
import { LeaveMessageButton, RoundButton, useLeaveMessage } from "./CallScreen";
import type { LeaveMessageKind } from "#lib/calls/leave-message";
import { callStatus, codeLabel, groupCameraAvailable, groupCaller, type CallParticipant, type CallView } from "#lib/calls/state";
import { encryptionLabel, encryptionSentence } from "#lib/encryption-label";
import "./CallScreen.css";
import "./GroupCallScreen.css";

export interface GroupCallScreenProps {
  call: CallView & { group: NonNullable<CallView["group"]> };
  /** The group's picture. */
  groupAvatar: string;
  /** A participant's picture (app person id, "me" for this device). */
  avatarOf(personId: string): string;
  onAccept(video: boolean): void;
  onDecline(): void;
  onHangUp(): void;
  onToggleMute(): void;
  onToggleCamera(): void;
  onSwitchCamera(): void;
  onMinimize(): void;
  onDismiss(): void;
  /** Call transcription: the toggle and the consent prompt (docs/specs/voice-transcription.md "D. Calls"). */
  onTranscribe?(action: "toggle" | "allow" | "decline"): void;
  /** "Leave a voice message" / "Record a video message" while nobody has joined your group call. */
  onLeaveMessage?(): void;
  /** Previews: the leave-a-message button to show. */
  leaveMessage?: LeaveMessageKind | null;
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

/** "Lena and Sam are in the call", "Lena, Sam and 2 others are in the call". */
export function inCallLine(names: string[]) {
  if (!names.length) return "";
  if (names.length === 1) return t("calls.groupOneInCall", { name: names[0] });
  if (names.length <= 3) return t("calls.groupListInCall", { names: formatList(names) });
  return t("calls.groupMoreInCall", { first: names[0], second: names[1], count: names.length - 2 });
}

function Tile({ person, avatar, facing }: { person: CallParticipant; avatar: string; facing: "user" | "environment" }) {
  const video = person.camera && person.stream;
  const state = person.state === "connecting" ? t("calls.statusConnecting") : person.state === "reconnecting" ? t("calls.groupReconnecting") : null;
  const label = [person.self ? t("calls.groupSelf") : person.name, person.muted ? t("calls.groupMuted") : null, state, person.speaking ? t("calls.groupSpeaking") : null].filter(Boolean).join(", ");
  return (
    <li className={["group-tile", person.speaking ? "speaking" : "", state ? "waiting" : "", video ? "has-video" : ""].filter(Boolean).join(" ")}
      aria-label={label} data-participant={person.self ? "self" : person.id} data-component="GroupCallScreen">
      {video ? (
        <CallVideo stream={person.stream} mirrored={person.self && facing === "user"} className="group-tile-video" />
      ) : (
        <img className="group-tile-avatar" src={avatar} alt="" />
      )}
      <span className="group-tile-name" aria-hidden="true">
        {person.muted ? <CallIcon name="micOff" size={15} /> : null}
        {person.self ? t("calls.groupSelf") : person.name}
      </span>
      {state ? <span className="group-tile-state" aria-hidden="true">{state}</span> : null}
    </li>
  );
}

export default function GroupCallScreen(props: GroupCallScreenProps) {
  const { call } = props;
  const g = call.group;
  const now = useNow(props.now, call.phase === "active");
  const status = callStatus(call, now);
  const offer = useLeaveMessage(call, props.leaveMessage);
  const join = useRef<HTMLButtonElement>(null);
  const hangup = useRef<HTMLButtonElement>(null);
  const more = useRef<HTMLButtonElement>(null);
  const menuItem = useRef<HTMLButtonElement>(null);
  const done = useRef<HTMLButtonElement>(null);
  const [menu, setMenu] = useState(false);
  const [verify, setVerify] = useState(false);
  /** The camera button was pressed while every video seat is taken: say why. */
  const [seatNote, setSeatNote] = useState(false);
  /** The greyed-out Transcribe toggle was tapped: the note says why. */
  const [explain, setExplain] = useState(false);
  useEffect(() => {
    (call.phase === "incoming" ? join.current : hangup.current)?.focus();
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
    const audioOnly = video && g.videoFull;
    const names = g.participants.filter((p) => !p.self).map((p) => p.name);
    return (
      <div className="call-incoming-backdrop" data-component="GroupCallScreen">
        <section className="call-incoming group-incoming" role="alertdialog" aria-modal="true" aria-labelledby="group-incoming-title"
          aria-describedby="group-incoming-kind group-incoming-who" data-component="GroupCallScreen">
          <img className="call-avatar call-pulse" src={props.groupAvatar} alt="" />
          <h2 id="group-incoming-title">{call.title}</h2>
          <p id="group-incoming-who" className="group-incoming-who">{groupCaller(call)}</p>
          <p id="group-incoming-kind" className="call-kind" data-encryption={call.postQuantum ? "post-quantum" : "classical"}>
            <CallIcon name="lock" size={16} /> {t(video ? "calls.groupKindVideoEncrypted" : "calls.groupKindVoiceEncrypted", { encryption: encryptionLabel(call.postQuantum) })}
          </p>
          {names.length ? (
            <div className="group-incoming-people">
              <span className="group-incoming-faces" aria-hidden="true">
                {g.participants.filter((p) => !p.self).slice(0, 4).map((p) => <img key={p.id} src={props.avatarOf(p.personId)} alt="" />)}
              </span>
              <span>{inCallLine(names)}</span>
            </div>
          ) : null}
          {audioOnly ? (
            <p className="group-incoming-full" role="status">
              {t("calls.groupVideoSeatsFull", { count: g.videoSeats })}
            </p>
          ) : null}
          <div className="call-incoming-actions">
            <RoundButton label={audioOnly ? t("calls.groupNotNow") : t("calls.groupDecline", { title: call.title })} icon="hangup" tone="decline"
              text={audioOnly ? t("calls.groupNotNow") : t("calls.decline")} onClick={props.onDecline} />
            <RoundButton buttonRef={join} label={audioOnly ? t("calls.groupJoinAudioA11y", { title: call.title }) : t(video ? "calls.groupJoinVideoA11y" : "calls.groupJoinA11y", { title: call.title })}
              icon={video && !audioOnly ? "video" : "phone"} tone="accept" text={audioOnly ? t("calls.groupJoinAudio") : t("calls.groupJoin")} onClick={() => props.onAccept(true)} />
          </div>
          {video && !audioOnly ? (
            <button type="button" className="call-text-button" onClick={() => props.onAccept(false)} data-component="GroupCallScreen">
              {t("calls.groupJoinCameraOff")}
            </button>
          ) : null}
        </section>
      </div>
    );
  }

  const ended = call.phase === "ended";
  const active = call.phase === "active";
  const self = g.participants.find((p) => p.self);
  const cameraAvailable = groupCameraAvailable(call);
  const audioOnly = call.media === "video" && !!self && !self.video && !cameraAvailable;
  const people = g.participants.length ? g.participants : [];
  // Transcription names participants by id: "You" for this device, else the person's name.
  const nameOf = (id: string) => (id === call.me ? t("calls.you") : g.participants.find((p) => p.id === id)?.name ?? t("calls.someone"));
  if (explain && transcribeUI(call, nameOf).action) setExplain(false);
  return (
    <section className={["call-screen", "group-call", ended ? "ended" : ""].filter(Boolean).join(" ")} role="dialog" aria-modal="true"
      aria-label={t("notifications.callingGroupOnly", { group: call.title })} data-component="GroupCallScreen">
      <header className="call-top">
        {!ended ? (
          <button type="button" className="call-minimize" onClick={props.onMinimize} aria-label={t("calls.a11yMinimize")} data-component="GroupCallScreen">
            <CallIcon name="minimize" size={26} />
          </button>
        ) : <span />}
        <p className="call-kind" data-encryption={call.postQuantum ? "post-quantum" : "classical"} aria-label={encryptionSentence("call", call.postQuantum)}>
          <CallIcon name="lock" size={16} /> {encryptionLabel(call.postQuantum)}
        </p>
        {!ended && call.code ? (
          <div className="call-menu-wrap">
            <button ref={more} type="button" className="call-minimize call-more" aria-label={t("calls.a11yOptions")} aria-haspopup="menu" aria-expanded={menu}
              onClick={() => setMenu((open) => !open)} data-component="GroupCallScreen">
              <CallIcon name="more" size={24} />
            </button>
            {menu ? (
              <div className="call-menu" role="menu" aria-label={t("calls.a11yOptions")} data-component="GroupCallScreen">
                <button ref={menuItem} type="button" role="menuitem" data-component="GroupCallScreen" onClick={() => { setMenu(false); setVerify(true); }}>
                  <CallIcon name="lock" size={18} /> {t("calls.verifyEncryption")}
                </button>
              </div>
            ) : null}
          </div>
        ) : <span />}
      </header>
      <div className="group-call-title">
        <img className="group-call-photo" src={props.groupAvatar} alt="" />
        <div>
          <h2>{call.title}</h2>
          <p className="call-status" role="status" aria-live={active ? "off" : "polite"}>{status}</p>
        </div>
      </div>
      {active && call.relayed ? (
        <p className="call-relay"><CallIcon name="relay" size={16} /> {t("calls.groupRelayed")}</p>
      ) : null}
      {!ended ? (
        <ul className="group-grid" data-count={people.length} aria-label={t("calls.groupParticipants")}>
          {people.map((p) => <Tile key={p.id} person={p} avatar={props.avatarOf(p.personId)} facing={call.facing} />)}
        </ul>
      ) : (
        <div className="group-ended"><img className="call-avatar" src={props.groupAvatar} alt="" /></div>
      )}
      {verify && call.code && !ended ? (
        <div className="call-code call-verify compact" role="group" aria-label={codeLabel(call.code)} data-component="GroupCallScreen">
          <p className="call-verify-title" aria-hidden="true">{t("calls.verifyEncryption")}</p>
          <p className="call-code-text" data-encryption={call.postQuantum ? "post-quantum" : "classical"}>{encryptionSentence("call", call.postQuantum)}</p>
          <p className="call-code-emoji" aria-hidden="true">{call.code.emoji.map((e, i) => <span key={i}>{e}</span>)}</p>
          <p className="call-code-text">{t("calls.groupCompare")}</p>
          <button ref={done} type="button" className="call-text-button" onClick={() => { setVerify(false); more.current?.focus(); }} data-component="GroupCallScreen">
            {t("common.done")}
          </button>
        </div>
      ) : null}
      {!ended && (audioOnly || seatNote) ? (
        <p className="call-note group-seat-note" role="status">
          {t(audioOnly ? "calls.groupVideoSeatsAudio" : "calls.groupVideoSeats", { count: g.videoSeats })}
        </p>
      ) : null}
      {!ended ? <TranscribePanel call={call} nameOf={nameOf} onTranscribe={props.onTranscribe} owner="GroupCallScreen" /> : null}
      {offer && props.onLeaveMessage ? <LeaveMessageButton kind={offer} onClick={props.onLeaveMessage} /> : null}
      <div className="call-controls">
        {ended ? (
          <button type="button" className="call-round neutral" onClick={props.onDismiss} aria-label={t("common.close")} data-component="GroupCallScreen">
            <span className="call-close-x" aria-hidden="true">×</span>
            <span>{t("common.close")}</span>
          </button>
        ) : (
          <>
            <RoundButton label={call.muted ? t("calls.unmute") : t("calls.mute")} icon={call.muted ? "micOff" : "mic"} tone={call.muted ? "on" : undefined}
              pressed={call.muted} text={call.muted ? t("calls.unmute") : t("calls.mute")} onClick={props.onToggleMute} />
            <RoundButton label={call.camera ? t("calls.a11yCameraOff") : cameraAvailable ? t("calls.a11yCameraOn") : t("calls.groupCameraUnavailable")}
              icon={call.camera ? "video" : "videoOff"} tone={call.camera ? undefined : "on"} pressed={call.camera} text={t("calls.camera")}
              onClick={() => { if (call.camera || cameraAvailable) props.onToggleCamera(); else setSeatNote(true); }} />
            {call.camera && call.canSwitch ? <RoundButton label={t("calls.a11ySwitchCamera")} icon="flip" text={t("calls.flip")} onClick={props.onSwitchCamera} /> : null}
            <TranscribeToggle call={call} nameOf={nameOf} onTranscribe={props.onTranscribe} owner="GroupCallScreen" explain={explain} setExplain={setExplain} />
            <RoundButton buttonRef={hangup} label={t("calls.groupLeaveA11y")} icon="hangup" tone="decline" text={t("calls.groupLeave")} onClick={props.onHangUp} />
          </>
        )}
      </div>
      {!ended ? <TranscribeNote call={call} nameOf={nameOf} owner="GroupCallScreen" explain={explain} /> : null}
    </section>
  );
}
