import { REFINED } from "#lib/refined";
import type { MetOpening } from "#lib/met-opening";
import Lucide from "./Lucide";
import MetCard from "./MetCard";
import MapPreview from "./MapPreview";
import NavigateAction from "./NavigateAction";
import { disappearingLabel } from "#lib/disappearing";
import { meetingDetail } from "#lib/meeting-date";
import { t } from "#lib/i18n";
import "./ChatStart.css";

export type ChatStartMeeting = { name?: string; city?: string; date?: string; latitude?: number; longitude?: number };

interface Props {
  name: string;
  avatar: string;
  profileHref: string;
  onProfile?: (event: React.MouseEvent) => void;
  meeting?: ChatStartMeeting | null;
  /** Refined: what the "You met here" card opens. */
  metOpening?: MetOpening;
  /** Refined: its pencil, change where you met. */
  onEditMeeting?: () => void;
  /** Demo chats have no encryption to report. */
  encryption?: { postQuantum?: boolean; hint?: React.ReactNode } | null;
  demoNote?: string;
  /** Absent for message requests: there is nothing to set yet. */
  settings?: { disappearing?: number; muted: boolean; onOpen: () => void };
}

const Glyph = ({ d }: { d: string }) => <svg viewBox="0 0 24 24" width="16" height="16" aria-hidden="true">
  <path d={d} fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" /></svg>;
const LOCK = "M7 11h10a1 1 0 0 1 1 1v7a1 1 0 0 1-1 1H7a1 1 0 0 1-1-1v-7a1 1 0 0 1 1-1Zm1.5 0V8a3.5 3.5 0 0 1 7 0v3";
const TIMER = "M12 20.5a7.5 7.5 0 1 0 0-15 7.5 7.5 0 0 0 0 15ZM12 9v4.2l2.6 1.6M10 3.5h4";
const BELL = "M6 16.5V11a6 6 0 0 1 12 0v5.5l1.5 1.5h-15L6 16.5Zm4 4h4";
const BELL_OFF = `${BELL}M4 4l16 16`;

/** The start of a one-to-one chat: who this is, how you met, and how the chat is set up. */
export default function ChatStart({ name, avatar, profileHref, onProfile, meeting, metOpening, onEditMeeting, encryption, demoNote, settings }: Props) {
  const place = meeting?.name?.trim() || meeting?.city?.trim() || "";
  const city = meeting?.city?.trim();
  const when = meeting?.date && meeting.date.length >= 4 ? meetingDetail(meeting.date) : "";
  const point = typeof meeting?.latitude === "number" && typeof meeting.longitude === "number"
    ? { latitude: meeting.latitude, longitude: meeting.longitude } : null;
  // The refined start: where you met and how the chat is encrypted. The name stands in the header,
  // the settings behind "…"; a disappearing chat still says so here.
  if (REFINED) return <section className="chat-start refined" data-testid="chat-start" data-component="ChatStart">
    {place ? <div className="chat-start-meeting" data-system="meeting"><MetCard place={{ name: place, date: meeting?.date }} opening={metOpening} onEdit={onEditMeeting}
      picture={point ? <MapPreview {...point} zoom={15} small passive description={t("places.mapOfMeetingPlace")} /> : undefined} />
      {point ? <NavigateAction round={44} place={{ name: place, address: city ?? "", ...point }} /> : null}</div> : null}
    {encryption ? <p className="chat-start-lock device-note">
      <span data-encryption={encryption.postQuantum ? "post-quantum" : "classical"}>
        <Lucide name="lock" size={14} />{encryption.postQuantum ? t("privacy.chatStartPq") : t("privacy.chatStartClassic")}
        {encryption.hint ? <small>{encryption.hint}</small> : null}
      </span>
    </p> : demoNote ? <p className="chat-start-lock device-note"><span><Lucide name="lock" size={14} />{demoNote}</span></p> : null}
    {settings?.disappearing ? <button type="button" className="chat-start-timer" data-testid="disappearing-top" data-on="" onClick={settings.onOpen}>
      <Lucide name="clock" size={14} />{t("chats.disappearingTitle")}: {disappearingLabel(settings.disappearing)}
    </button> : null}
  </section>;
  return <section className="chat-start" data-testid="chat-start" data-component="ChatStart">
    <a className="chat-start-who" href={profileHref} onClick={onProfile}>
      <img src={avatar} alt="" />
      <strong>{name}</strong>
    </a>
    {place ? <div className="chat-start-card chat-start-met" data-system="meeting">
      <h3>{t("chats.howYouMet")}</h3>
      <p>{when ? t("chats.youMetAtWhen", { place, when }) : t("chats.youMetAt", { place })}</p>
      {city && city !== place ? <p className="chat-start-city">{city}</p> : null}
      {point ? <NavigateAction place={{ name: place, address: city ?? "", ...point }}
        trigger={t("spaces.navigate")}>
        <MapPreview {...point} zoom={15} small passive description={t("places.mapOfMeetingPlace")} />
      </NavigateAction> : null}
    </div> : null}
    {encryption ? <p className="chat-start-lock device-note">
      <span data-encryption={encryption.postQuantum ? "post-quantum" : "classical"}>
        <Glyph d={LOCK} />
        {encryption.postQuantum ? t("privacy.chatStartPq") : t("privacy.chatStartClassic")}
        {encryption.hint ? <small>{encryption.hint}</small> : null}
      </span>
    </p> : demoNote ? <p className="chat-start-lock device-note"><span><Glyph d={LOCK} />{demoNote}</span></p> : null}
    {settings ? <div className="chat-start-card chat-start-settings">
      <button type="button" data-testid="disappearing-top" data-on={settings.disappearing ? "" : undefined} onClick={settings.onOpen}>
        <Glyph d={TIMER} /><span>{t("chats.disappearingTitle")}</span><em>{disappearingLabel(settings.disappearing)}</em>
      </button>
      <button type="button" data-testid="chat-start-notifications" onClick={settings.onOpen}>
        <Glyph d={settings.muted ? BELL_OFF : BELL} /><span>{t("chats.startNotifications")}</span>
        <em>{settings.muted ? t("chats.startMuted") : t("chats.startOn")}</em>
      </button>
    </div> : null}
  </section>;
}
