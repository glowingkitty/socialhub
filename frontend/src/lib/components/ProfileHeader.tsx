import ActionIcon from "./ActionIcon";
import CallIcon from "./CallIcons";
import { t } from "#lib/i18n";
import { meetingSummary } from "#lib/meeting-date";
import { REFINED } from "#lib/refined";
import MetCard from "./MetCard";
import type { MetOpening } from "#lib/met-opening";
import MetPicture from "./MetPicture";
import Lucide from "./Lucide";
import ReachIcon from "./ReachIcon";
import RoundButton from "./RoundButton";
import ActionRow from "./ActionRow";
import RelationSheet, { type RelationAction } from "./RelationSheet";
import VerifiedBadge from "./VerifiedBadge";
import AudienceIcon from "./AudienceIcon";
import { privateNameOf, usernameOf } from "#lib/display-name";
import DummyLabel, { DummyHint } from "./DummyLabel";
import { FILLER_HINT } from "#lib/demo-filler";
import PersonIcon from "./PersonIcon";
import { useEffect, useId, useLayoutEffect, useRef, useState, type CSSProperties, type KeyboardEvent, type ReactNode } from "react";
import { createPortal } from "react-dom";
import { useStore } from "#lib/store";
import Modal from "#lib/Modal";
import "./ProfileHeader.css";
import { contactDisplayName } from "#lib/demo";
import { initials } from "#lib/contact-cards";
import { messageTarget } from "#lib/invite";
import { photoUrl } from "#lib/photo-store";
import type { MeetingPlace, Person, SavedContact } from "#lib/types";
import { UploadIcon } from "./ImageUpload";
import { useAvatarSrc } from "#lib/use-avatar-src";
import { importedWithoutMeeting } from "#lib/contact-cards";
import Glyph from "./ProfileGlyphs";
import { catchUp, contactKey, isNever, setCatchUpNever } from "#lib/catch-up";
import { relationOf } from "#lib/circle-order";
import { displayProfileBackground } from "#lib/profile-backgrounds";
import { backend } from "#lib/backend";
import BackgroundImage from "./BackgroundImage";
import { isLoadingAvatar } from "#lib/private-media-loading";

/** How you're connected once you've met: plain "Met" or "Close friend". */
export type Relation = "met" | "close-friend";

interface Props {
  readOnly?: boolean;
  dummy?: boolean;
  /** A SocialHub user (or your own profile)… */
  person?: Person;
  /** …or a manually saved contact. Both get the same header. */
  contact?: SavedContact;
  own?: boolean;
  photoConfirmation?: ReactNode;
  photoConfirmed?: boolean;
  /** A "We've met" request is waiting for their confirmation. */
  pending?: boolean;
  onFollow?: () => void;
  onMessage?: () => void;
  /** A saved contact who is not on SocialHub: the icon-only Invite button left of Message. */
  onInvite?: () => void;
  onCall?: () => void;
  /** Imported contact without a phone number: Call is disabled and the hint opens the Phone editor. */
  onAddPhone?: () => void;
  onConfirmMet?: () => void;
  onDeferMet?: () => void;
  onRemindMet?: () => void;
  /** A short label under the name, e.g. "Guest" (someone without an account). */
  tag?: string;
  /** Rough last seen (docs/specs/last-seen.md): "Active today"… for someone met in person. */
  lastSeen?: string | null;
  /** A message request to them waits for their answer. */
  pendingMessage?: boolean;
  /** Guests: "Sign up to send message requests" instead of "Message". */
  messageLabel?: string;
  /** Public profile of someone you haven't met (People directory, or a guest viewing): no
   * "We've met" control, only Follow and Message (docs/specs/message-requests.md). */
  hideMeet?: boolean;
  /** Sends the "We've met" request (after the confirmation sheet). */
  onMeet?: () => void;
  /** Withdraws a pending request ("Request sent"). */
  onWithdraw?: () => void;
  /** Met ↔ Close friend (connected people and saved contacts). */
  onRelation?: (relation: Relation) => void;
  /** Ends the connection (after its confirmation step). SocialHub people only. */
  onRemoveConnection?: () => void;
  /** Saved contacts: invite them to SocialHub. */
  /** Signed-up users with a public profile: share its link and QR code (lib/profile-share.ts), left of Message. */
  onShare?: () => void;
  /** Own profile: the name is edited in place (About me); tapping it goes there. */
  onEditName?: () => void;
  /** "You met at …": scroll to the We met here card; refined: the pencil, change where you met. */
  onMetAt?: () => void;
  /** Refined design: what the "You met here" card itself opens. */
  metOpening?: MetOpening;
  /** Refined design: your own note of where you met, when it differs from the person's data. */
  metPlace?: MeetingPlace;
  /** Refined design, your own profile: opens "Share my profile" with your code. */
  onShareOwn?: () => void;
  /** Refined design: report someone you met, from "How do you know…". */
  onReport?: () => void;
  /** Own profile (accounts): tapping the picture or the background opens its edit sheet. */
  mediaEditable?: boolean;
  onEditPicture?: (origin: HTMLElement | null) => void;
  onEditBackground?: () => void;
}

const icon = (children: ReactNode) => (
  <svg width="22" height="22" viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="1.9" strokeLinecap="round" strokeLinejoin="round">
    {children}
  </svg>
);
const icons = {
  follow: icon(
    <>
      <circle cx="9.5" cy="8" r="3.6" />
      <path d="M3 19.5c.7-3.4 3.3-5.3 6.5-5.3s5.8 1.9 6.5 5.3M18.5 7.5v6M15.5 10.5h6" />
    </>,
  ),
  following: icon(
    <>
      <circle cx="9.5" cy="8" r="3.6" fill="currentColor" />
      <path d="M3 19.5c.7-3.4 3.3-5.3 6.5-5.3s5.8 1.9 6.5 5.3M15.6 10.6l2 2 3.9-4.1" />
    </>,
  ),
  message: icon(<path d="M4.5 18.8V6.5A2.5 2.5 0 0 1 7 4h10a2.5 2.5 0 0 1 2.5 2.5v7.2a2.5 2.5 0 0 1-2.5 2.5H8.3z" />),
  share: icon(
    <>
      <path d="M12 14.5V4m0 0L8 8m4-4 4 4" />
      <path d="M7.5 11H6.5A2 2 0 0 0 4.5 13v5.5a2 2 0 0 0 2 2h11a2 2 0 0 0 2-2V13a2 2 0 0 0-2-2h-1" />
    </>,
  ),
  met: icon(
    <>
      <circle cx="8" cy="8.3" r="3" />
      <circle cx="16.3" cy="8.3" r="3" />
      <path d="M2.8 19c.5-2.9 2.6-4.6 5.2-4.6 1.3 0 2.5.4 3.4 1.2M12.9 15.6c.9-.8 2.1-1.2 3.4-1.2 2.6 0 4.7 1.7 5.2 4.6" />
    </>,
  ),
  pending: icon(
    <>
      <circle cx="12" cy="12" r="8.2" />
      <path d="M12 7.6V12l3 2" />
    </>,
  ),
  chevron: (
    <svg className="chevron" width="12" height="12" viewBox="0 0 12 12" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
      <path d="M2.5 4.5 6 8l3.5-3.5" />
    </svg>
  ),
  check: (
    <svg width="16" height="16" viewBox="0 0 16 16" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
      <path d="m3.5 8.5 3 3 6-7" />
    </svg>
  ),
};

/** A smaller secondary action beside the main one: icon above a short visible label. */
function SideAction({ label, pressed, onClick, children, title, disabled }: { label: ReactNode; pressed?: boolean; onClick?: () => void; children: ReactNode; title?: string; disabled?: boolean }) {
  return (
    <button type="button" aria-pressed={pressed} onClick={onClick} title={title} disabled={disabled} className="side-action" data-component="ProfileHeader">
      {children}
      <span className="side-label" data-component="ProfileHeader">
        {label}
      </span>
    </button>
  );
}

/** The button stays narrow ("Close ▾"); the menu items keep the full wording. */
const RELATION_LABEL = { met: "profile.relationMet", "close-friend": "profile.relationCloseShort" } as const;
const RELATION_NAME = { met: "profile.relationMet", "close-friend": "profile.relationClose" } as const;

/**
 * "Met ▾" / "Close friend ▾": the connection once you've met. A menu with the two states
 * (current one checked) and, for SocialHub people, "Remove connection" (confirmed first).
 */
function RelationMenu({ relation, onRelation, onRemove, extra, onlyExtra }: { relation: Relation; onRelation?: (relation: Relation) => void; onRemove?: () => void; extra?: { label: string; onSelect: () => void }; onlyExtra?: boolean }) {
  const [open, setOpen] = useState(false);
  // The header clips its oversized curve, so the menu is placed against the viewport,
  // under the button's right edge.
  const [place, setPlace] = useState<{ top: number; right: number } | null>(null);
  const menuId = useId();
  const wrap = useRef<HTMLDivElement>(null);
  const trigger = useRef<HTMLButtonElement>(null);
  const items = () => [...(document.getElementById(menuId)?.querySelectorAll<HTMLButtonElement>("[role^=menuitem]") ?? [])];

  // Focus the current state when the menu opens; close on an outside press.
  useEffect(() => {
    if (!open) return;
    const away = () => close(false);
    addEventListener("resize", away);
    addEventListener("scroll", away, { capture: true, passive: true });
    (items().find((item) => item.getAttribute("aria-checked") === "true") ?? items()[0])?.focus();
    const outside = (event: PointerEvent) => {
      const target = event.target as Node;
      if (!(target instanceof Element && target.closest(".relation-menu-backdrop")) &&
          !wrap.current?.contains(target) && !document.getElementById(menuId)?.contains(target)) setOpen(false);
    };
    document.addEventListener("pointerdown", outside, true);
    return () => {
      document.removeEventListener("pointerdown", outside, true);
      removeEventListener("resize", away);
      removeEventListener("scroll", away, { capture: true });
    };
  }, [open]);

  function openMenu() {
    const box = trigger.current!.getBoundingClientRect();
    setPlace({ top: box.bottom + 6, right: Math.max(8, innerWidth - box.right) });
    setOpen(true);
  }
  function close(refocus = true) {
    setOpen(false);
    if (refocus) trigger.current?.focus();
  }
  function keys(event: KeyboardEvent<HTMLDivElement>) {
    const list = items();
    const index = list.indexOf(document.activeElement as HTMLButtonElement);
    if (event.key === "Escape") {
      event.preventDefault();
      event.stopPropagation();
      close();
    } else if (event.key === "ArrowDown" || event.key === "ArrowUp") {
      event.preventDefault();
      const step = event.key === "ArrowDown" ? 1 : -1;
      list[(index + step + list.length) % list.length]?.focus();
    } else if (event.key === "Home" || event.key === "End") {
      event.preventDefault();
      (event.key === "Home" ? list[0] : list.at(-1))?.focus();
    } else if (event.key === "Tab") close(false);
  }
  function choose(next: Relation) {
    if (next !== relation) onRelation?.(next);
    close();
  }

  return (
    <div ref={wrap} className="relation" onKeyDown={keys} data-component="ProfileHeader">
      <button
        ref={trigger}
        type="button"
        aria-haspopup="menu"
        aria-expanded={open}
        aria-controls={open ? menuId : undefined}
        onClick={() => (open ? close(false) : openMenu())}
        onKeyDown={(event) => {
          if (event.key === "ArrowDown" && !open) {
            event.preventDefault();
            openMenu();
          }
        }}
        className="side-action relation-trigger"
        data-relation={relation}
        aria-label={onlyExtra ? t("common.more") : undefined}
        data-component="ProfileHeader"
      >
        {onlyExtra ? <span className="more-dots" aria-hidden="true" data-component="ProfileHeader">…</span> : <>
          <AudienceIcon kind={relation === "close-friend" ? "close" : "met"} size={22} />
          <span className="side-label" data-component="ProfileHeader">
            <span className="sr-only">{t("profile.a11yConnectionState", { status: t(RELATION_NAME[relation]) })}</span>
            <span aria-hidden="true">{t(RELATION_LABEL[relation])}</span>
            {icons.chevron}
          </span>
        </>}
      </button>
      {open
        ? createPortal(
        <>
        <div aria-hidden="true" className="relation-menu-backdrop" onClick={() => close()} />
        <div id={menuId} role="menu" aria-label={t("profile.connectionMenu")} className="relation-menu" style={place ? { top: place.top, right: place.right } : undefined} data-component="ProfileHeader">
          {(onlyExtra ? [] : ["met", "close-friend"] as Relation[]).map((value) => (
            <button
              key={value}
              type="button"
              role="menuitemradio"
              aria-checked={relation === value}
              tabIndex={-1}
              onClick={() => choose(value)}
              className="relation-item"
              data-component="ProfileHeader"
            >
              <span className="relation-check" data-component="ProfileHeader">
                {relation === value ? icons.check : null}
              </span>
              <AudienceIcon kind={value === "close-friend" ? "close" : "met"} size={16} />{t(RELATION_NAME[value])}
            </button>
          ))}
          {extra ? (
            <>
              {onlyExtra ? null : <div role="separator" className="relation-separator" data-component="ProfileHeader" />}
              <button type="button" role="menuitem" tabIndex={-1} className="relation-item" data-component="ProfileHeader"
                onClick={() => { close(false); extra.onSelect(); }}>
                <span className="relation-check" data-component="ProfileHeader" />
                {extra.label}
              </button>
            </>
          ) : null}
          {onRemove ? (
            <>
              <div role="separator" className="relation-separator" data-component="ProfileHeader" />
              <button
                type="button"
                role="menuitem"
                tabIndex={-1}
                onClick={() => {
                  close(false);
                  onRemove();
                }}
                className="relation-item danger"
                data-component="ProfileHeader"
              >
                <span className="relation-check" data-component="ProfileHeader" />
                <ActionIcon name="unlink" size={16} />{t("profile.removeConnection")}
              </button>
            </>
          ) : null}
        </div>
        </>,
            document.body,
          )
        : null}
    </div>
  );
}

function PendingMetMenu({ name, onRemind, onCancel }: { name: string; onRemind?: () => void; onCancel?: () => void }) {
  const waiting = t("chats.waitingConfirm", { name });
  return (
    <details className="pending-met" data-component="ProfileHeader">
      <summary className="button outline">{waiting}</summary>
      <div className="pending-met-actions">
        {onRemind && <button className="button outline" type="button" onClick={(event) => {
          event.currentTarget.closest("details")?.removeAttribute("open");
          onRemind();
        }}>{t("profile.remindMet")}</button>}
        <button className="button outline" type="button" onClick={(event) => {
          event.currentTarget.closest("details")?.removeAttribute("open");
          onCancel?.();
        }}>{t("common.cancel")}</button>
      </div>
    </details>
  );
}

/** A small confirmation sheet (bottom sheet on phones, a compact dialog on desktop). */
export function ConfirmSheet({ title, body, confirm, danger = false, onConfirm, onCancel }: { title: string; body: string; confirm: string; danger?: boolean; onConfirm: () => void; onCancel: () => void }) {
  return (
    <Modal aria-label={title} onClose={onCancel} className="modal confirm-sheet" data-component="ProfileHeader">
      <h2 data-component="ProfileHeader">{title}</h2>
      <p data-component="ProfileHeader">{body}</p>
      <div className="confirm-actions" data-component="ProfileHeader">
        <button type="button" className="button outline" onClick={onCancel} data-component="ProfileHeader">
          {t("common.cancel")}
        </button>
        <button type="button" className={["button", danger ? "danger" : "primary"].join(" ")} onClick={onConfirm} autoFocus data-component="ProfileHeader">
          {confirm}
        </button>
      </div>
    </Modal>
  );
}

/**
 * The one profile header: curved header, round photo, name, where they live, where you met
 * (scrolls to the We met here card), an optional bio (SocialHub users) and the actions:
 * a wide primary "Message" with Follow on its left and the connection on its right.
 * Saved contacts: the same three buttons: Invite (left), Message (opens their preferred
 * messenger) and the Met / Close friend menu.
 */
/** The replace badge on the own picture and background (an original outline camera). */

export default function ProfileHeader(props: Props) {
  useStore();
  const { person, contact, own = false, readOnly = false, pending = false, pendingMessage = false, messageLabel, hideMeet = false, onFollow, onMessage, onInvite, onMeet, onWithdraw, onRelation, onRemoveConnection, onShare, onEditName, onMetAt, onEditPicture, onEditBackground } = props;
  // Own profile (owner request, 5 Dec 2026): small camera badges show the picture and the
  // background can be replaced. Never on other people's profiles.
  const badges = props.mediaEditable === true;
  // The background fills the visible part of the big circle (real accounts: the one this viewer
  // sees; demo people: their cover). None: the plain accent circle.
  const background = displayProfileBackground(person, contact ?? undefined);
  const personId = person?.id;
  useEffect(() => {
    if (personId && !own) backend().profileBackgrounds?.loadHeader?.(personId);
  }, [personId, own]);
  // The visible part of the circle as laid out (breakpoints and page layouts move it).
  const section = useRef<HTMLElement>(null);
  const [circle, setCircle] = useState<CSSProperties>({});
  const shaped = !!background || !!onEditBackground;
  useLayoutEffect(() => {
    const node = section.current?.querySelector<HTMLElement>(".header-circle");
    if (!shaped || !node) return;
    const measure = () => {
      const top = node.offsetTop;
      const w = node.offsetWidth;
      const h = node.offsetHeight;
      // The background badge sits inside the curved bottom edge, towards the right.
      const width = section.current!.offsetWidth;
      const dx = Math.min(width / 2 - 30, (w / 2) * 0.72);
      const edge = top + h / 2 + (h / 2) * Math.sqrt(Math.max(0, 1 - (dx / (w / 2)) ** 2));
      setCircle({ "--visible-h": `${Math.max(0, top + h)}px`, "--circle-rx": `${w / 2}px`, "--circle-ry": `${h / 2}px`, "--circle-cy": `${top + h / 2}px`,
        "--bg-badge-x": `${width / 2 + dx - 40}px`, "--bg-badge-y": `${Math.max(8, edge - 44)}px` } as CSSProperties);
    };
    measure();
    const observer = new ResizeObserver(measure);
    observer.observe(section.current!);
    observer.observe(node);
    addEventListener("resize", measure);
    return () => {
      observer.disconnect();
      removeEventListener("resize", measure);
    };
  }, [shaped]);
  const [sheet, setSheet] = useState<"meet" | "remove" | "relation" | null>(null);
  // Own profile: the private name large, @username small below (lib/display-name.ts).
  const name = contact ? contactDisplayName(contact) : person ? (own ? privateNameOf(person) : person.name) : "";
  const ownHandle = own && person ? usernameOf(person) : "";
  // People without a photo show the generated avatar of their identity; an own profile before
  // this device has an identity the generic person glyph (never a fixture picture).
  // The profile circle loads the medium size (≈1024 px; docs/specs/profile-images.md "Sizes").
  // A pinch-out on the circle or the background opens them like a tap (lib/pinch-navigation.ts
  // `data-pinch-open`), and the viewer carries the pinch on as zoom (ProfileZoomImage).
  const medium = useAvatarSrc(person, "medium");
  const photo = contact ? photoUrl(contact.photoId) : person ? medium || undefined : undefined;
  const first = name.split(" ")[0];
  // Saved contacts: Message opens their preferred messenger (shown in the tooltip).
  const messenger = contact ? messageTarget(contact) : null;
  const catchUpKey = contact ? contactKey(contact.id) : person && !own ? person.id : undefined;
  const catchUpItem = catchUpKey ? {
    label: isNever(catchUp.state, catchUpKey) ? t("notifications.catchUpResumeName", { name: (contact ? contactDisplayName(contact) : person?.name ?? "").split(" ")[0] })
      : t("notifications.catchUpStopName", { name: (contact ? contactDisplayName(contact) : person?.name ?? "").split(" ")[0] }),
    onSelect: () => setCatchUpNever(catchUpKey, !isNever(catchUp.state, catchUpKey)),
  } : undefined;
  const messageTitle = contact ? (messenger ? t("people.messageOn", { name: first, platform: messenger.label })
    // On SocialHub (a scanned code): they are written to right here.
    : contact.accounts?.some(({ kind }) => kind === "socialhub-peer" || kind === "socialhub-profile") ? undefined : t("people.noMessenger")) : undefined;
  const lives = contact
    ? contact.homeCities?.length
      ? contact.homeCities.join(" · ")
      : ""
    : [person?.homeCity ?? person?.location, person?.country].filter(Boolean).join(", ");
  const metAt = contact ? contact.meetingPlace : person && relationOf(person) !== "other" ? props.metPlace ?? person.meetingPlace : undefined;
  const bio = contact ? "" : person?.tagline;
  // Met or close friend (demo filler never counts, whatever its data says).
  const met = !contact && relationOf(person) !== "other";
  const call = met ? props.onCall : undefined;
  const centered = !!call && !!onMessage;
  const share = onShare && !contact && !own && !readOnly ? onShare : undefined;
  /** The three-button row (docs/ui/refined, `PhPerson`): call or follow, Message, how you know each other. */
  function refinedActions() {
    const know = met || (contact && !importedWithoutMeeting(contact));
    const start = contact || call ? { icon: "phone", filled: true, label: t("profile.callPerson"), onClick: props.onCall, disabled: !props.onCall } as const
      : !met && onFollow && person ? { icon: person.following ? "user-check" : "user-plus", label: person.following ? t("profile.following") : t("profile.follow"), "aria-pressed": !!person.following, onClick: onFollow } as const : undefined;
    const end = know ? <RoundButton tone="soft" size={60} iconSize={28} icon={relation === "close-friend" ? "heart" : "users"} art={<ReachIcon value={relation === "close-friend" ? "close" : "met"} size={28} />} className="relation-button" data-relation={relation}
        label={t("people.knowButton", { status: t(RELATION_NAME[relation]) })} aria-haspopup="dialog" onClick={() => setSheet("relation")} />
      : contact ? <RelationMenu relation={relation} extra={catchUpItem} onlyExtra />
      : pending || props.onConfirmMet || hideMeet ? undefined
      : <RoundButton tone="soft" size={60} iconSize={28} icon="users" label={t("profile.weMet")} onClick={() => setSheet("meet")} />;
    return <div className="refined-actions" data-component="ProfileHeader">
      {onMessage ? <ActionRow start={start} main={{ icon: "message-circle", filled: true, label: pendingMessage ? t("profile.requestSent") : messageLabel ?? t("profile.message"), title: messageTitle, onClick: onMessage }}
        end={end} /> : start || end ? <div className="action-row" data-component="ActionRow">{start ? <RoundButton tone="soft" size={60} iconSize={28} {...start} /> : null}{end}</div> : null}
      {onInvite ? <button type="button" className="refined-more-action" onClick={onInvite}><Lucide name="user-plus" size={18} />{t("people.a11yInviteName", { name: first })}</button> : null}
      {props.onConfirmMet && !met ? <div className="pending-met-actions" data-component="ProfileHeader">
        <button className="button primary" type="button" onClick={props.onConfirmMet}>{t("profile.confirmMet")}</button>
        <button className="button outline" type="button" onClick={props.onDeferMet}>{t("profile.notNow")}</button>
      </div> : pending && !met ? <PendingMetMenu name={first} onRemind={props.onRemindMet} onCancel={onWithdraw} /> : null}
    </div>;
  }
  const relationActions: RelationAction[] = [
    ...(onRemoveConnection && met ? [{ icon: "user-minus", label: t("common.remove"), onSelect: () => setSheet("remove") } as const] : []),
    ...(props.onReport && met ? [{ icon: "flag", label: t("profile.report"), onSelect: props.onReport } as const] : []),
    ...(share && met ? [{ icon: "share-2", label: t("common.share"), onSelect: share } as const] : []),
    ...(catchUpItem ? [{ icon: "bell", label: catchUpItem.label, onSelect: catchUpItem.onSelect } as const] : []),
  ];
  const relation: Relation = (contact ? contact.closeFriend : person?.closeFriend) ? "close-friend" : "met";

  return (
    <section ref={section} style={circle} data-relation={REFINED ? relation : undefined} data-node-id="144:1577" className={["profile-header", contact ? "contact-header" : ""].filter(Boolean).join(" ")} data-component="ProfileHeader">
      <div aria-hidden="true" className="header-circle" data-component="ProfileHeader"></div>
      {background ? (
        <div className="header-bg" data-has-background={background.generated ? undefined : "true"}
          data-background-placeholder={background.generated ? "" : undefined}
          data-loading={background.loading ? "private" : undefined} aria-hidden="true" data-component="ProfileHeader">
          {contact || background.generated
            ? <img className="contact-background" src={background.header} alt="" />
            : <BackgroundImage src={background.header} crop={background.crop.header} />}
        </div>
      ) : null}
      {onEditBackground ? (
        <button type="button" className="header-bg-edit" data-pinch-open onClick={onEditBackground} aria-label={props.mediaEditable === false ? t("profile.viewProfileBackground") : t("profile.a11yChangeBackground")} title={props.mediaEditable === false ? t("profile.viewProfileBackground") : t("profile.a11yChangeBackground")} data-component="ProfileHeader" />
      ) : null}
      {onEditBackground && badges ? <span className="edit-badge bg-badge" aria-hidden="true" data-edit-badge="background" data-component="ProfileHeader"><UploadIcon /></span> : null}
      <div className="portrait-wrap" data-component="ProfileHeader">
        {photo ? (
          <img src={photo} alt={contact ? t("people.photoOf", { name }) : name} width={170} height={170} className="portrait"
            data-loading={!contact && isLoadingAvatar(person?.avatar) ? "private" : undefined}
            aria-busy={!contact && isLoadingAvatar(person?.avatar) ? true : undefined} data-component="ProfileHeader" />
        ) : (
          own ? (
            <span className="portrait person-glyph" role="img" aria-label={name} data-component="ProfileHeader">
              <PersonIcon />
            </span>
          ) : (
            <span className="portrait initials" aria-hidden="true" data-component="ProfileHeader">
              {initials(name)}
            </span>
          )
        )}
        {onEditPicture ? (
          <button type="button" className="portrait-edit" data-pinch-open onClick={(event) => onEditPicture(event.currentTarget.parentElement)} aria-label={props.mediaEditable === false ? t("profile.viewProfilePicture") : t("profile.a11yChangePictures")} title={props.mediaEditable === false ? t("profile.viewProfilePicture") : t("profile.a11yChangePictures")} data-component="ProfileHeader" />
        ) : null}
        {onEditPicture && badges ? <span className="edit-badge portrait-badge" aria-hidden="true" data-edit-badge="picture" data-component="ProfileHeader"><UploadIcon /></span> : null}
        {props.dummy ? <DummyLabel overlay /> : null}
        {(REFINED ? !met : met) && share ? (
          <button type="button" className="button outline portrait-share" onClick={share}
            aria-label={t("profile.a11ySharePublicProfile", { name: first })}>
            {icons.share}
          </button>
        ) : null}
      </div>
      {props.photoConfirmation}
      <h1 id={contact ? "saved-contact-name" : undefined} aria-label={onEditName ? name : undefined} data-component="ProfileHeader">
        {onEditName ? (
          <button type="button" className="name-edit" onClick={onEditName} aria-label={t("profile.a11yEditYourName", { name })} data-component="ProfileHeader">{name}</button>
        ) : name}
        {!contact && props.photoConfirmed ? <VerifiedBadge /> : null}
      </h1>
      {props.tag ? <p className="profile-tag" data-profile-tag data-component="ProfileHeader">{props.tag}</p> : null}
      {ownHandle && ownHandle !== name ? <p className="profile-handle" data-profile-handle data-component="ProfileHeader">@{ownHandle}</p> : null}
      {props.lastSeen ? <p className="profile-last-seen" data-testid="profile-last-seen" data-component="ProfileHeader">{props.lastSeen}</p> : null}
      {lives && REFINED ? (
        <p className="lives-in" title={lives} data-component="ProfileHeader">
          <Lucide name="house" size={19} /><span className="sr-only">{t("profile.livesIn", { place: lives })}</span><span aria-hidden="true">{contact ? lives : person?.homeCity ?? person?.location}</span>
        </p>
      ) : lives ? (
        <p className="lives-in" data-component="ProfileHeader">
          {t("profile.livesIn", { place: lives })}
        </p>
      ) : null}
      {metAt && REFINED ? <MetCard place={metAt} picture={<MetPicture place={metAt} disc={30} />} opening={props.metOpening} onEdit={onMetAt} /> : metAt ? (
        <p className="met-at-line" data-component="ProfileHeader">
          <button type="button" className="met-at" onClick={onMetAt} data-component="ProfileHeader">
            {meetingSummary(metAt)}
          </button>
        </p>
      ) : null}
      {bio && !REFINED ? (
        <p className="description" data-component="ProfileHeader">
          {bio}
        </p>
      ) : null}
      {readOnly && props.dummy ? <DummyHint>{FILLER_HINT.profile}</DummyHint> : null}
      {!readOnly && REFINED && own ? props.onEditName ? <div className="refined-actions" data-component="ProfileHeader">
        <ActionRow start={props.onShareOwn ? { icon: "qr-code", label: t("profile.shareMyCode"), onClick: props.onShareOwn } : undefined} main={{ icon: "pencil", label: t("common.edit"), onClick: props.onEditName }}
          end={props.onShareOwn ? { icon: "share-2", filled: true, label: t("common.share"), onClick: props.onShareOwn } : undefined} />
      </div> : null : !readOnly && REFINED ? refinedActions() : !readOnly ? <div className={["actions", own ? "own" : "", contact ? "contact-actions" : "", share && !met ? "with-share" : "", centered ? "with-call" : ""].filter(Boolean).join(" ")} data-component="ProfileHeader">
        {own ? null : contact ? (
          <>
            <SideAction label={t("profile.callPerson")} onClick={props.onCall} disabled={!props.onCall}>
              <CallIcon name="phone" size={22} />
            </SideAction>
            <button type="button" onClick={onMessage} title={messageTitle} className="primary-action" data-component="ProfileHeader">
              {icons.message}
              <span data-component="ProfileHeader">{t("profile.message")}</span>
            </button>
            {onInvite ? (
              <button type="button" onClick={onInvite} className="side-action invite-action" aria-label={t("profile.invite")} title={t("people.a11yInviteName", { name: first })} data-component="ProfileHeader">
                <Glyph name="invite" size={22} />
              </button>
            ) : null}
            {!importedWithoutMeeting(contact) ? <RelationMenu relation={relation} onRelation={onRelation} extra={catchUpItem} /> : <RelationMenu relation={relation} extra={catchUpItem} onlyExtra />}
          </>
        ) : person ? (
          <>
            {/* Follow only for people you haven't met: met people's and close friends' posts are already yours to see. */}
            {!met && onFollow ? (
              <SideAction label={person.following ? t("profile.following") : t("profile.follow")} pressed={person.following} onClick={onFollow}>
                {person.following ? icons.following : icons.follow}
              </SideAction>
            ) : null}
            {/* Share their PUBLIC profile (owner, 5 Dec 2026): only for signed-up users who have one. */}
            {!met && share ? (
              <SideAction label={t("common.share")} onClick={share} title={t("profile.a11ySharePublicProfile", { name: first })}>
                {icons.share}
              </SideAction>
            ) : null}
            {call ? <SideAction label={t("profile.callPerson")} onClick={call}>
              <CallIcon name="phone" size={22} />
            </SideAction> : null}
            {/* Hidden for people who don't take message requests (docs/specs/message-requests.md). */}
            {onMessage ? <button type="button" onClick={onMessage} title={messageTitle} className="primary-action" data-component="ProfileHeader">
              {icons.message}
              <span data-component="ProfileHeader">{pendingMessage ? t("profile.requestSent") : messageLabel ?? t("profile.message")}</span>
            </button> : null}
            {met ? (
              <RelationMenu relation={relation} onRelation={onRelation} onRemove={() => setSheet("remove")} extra={catchUpItem} />
            ) : props.onConfirmMet ? (
              <div className="pending-met-actions" data-component="ProfileHeader">
                <button className="button primary" type="button" onClick={props.onConfirmMet}>{t("profile.confirmMet")}</button>
                <button className="button outline" type="button" onClick={props.onDeferMet}>{t("profile.notNow")}</button>
              </div>
            ) : pending ? (
              <PendingMetMenu name={first} onRemind={props.onRemindMet} onCancel={onWithdraw} />
            ) : hideMeet ? null : (
              <SideAction label={t("profile.weMet")} onClick={() => setSheet("meet")}>
                {icons.met}
              </SideAction>
            )}
          </>
        ) : null}
      </div> : null}
      {!readOnly && contact && !props.onCall && props.onAddPhone ? (
        <button type="button" className="call-hint" onClick={props.onAddPhone} data-component="ProfileHeader">{t("profile.noPhoneAdd")}</button>
      ) : null}
      {sheet === "relation" ? <RelationSheet name={first} photo={photo} relation={relation} actions={relationActions} onClose={() => setSheet(null)}
        portrait={photo ? <img src={photo} alt="" /> : <span>{initials(name)}</span>} onRelation={(next) => onRelation?.(next)} /> : null}
      {sheet === "meet" ? (
        <ConfirmSheet
          title={t("profile.tellMetTitle", { name: first })}
          body={t("profile.tellMetBody")}
          confirm={t("common.send")}
          onCancel={() => setSheet(null)}
          onConfirm={() => {
            setSheet(null);
            onMeet?.();
          }}
        />
      ) : null}
      {sheet === "remove" ? (
        <ConfirmSheet
          title={t("profile.removeConnectionTitle", { name: first })}
          body={t("profile.removeConnectionBody")}
          confirm={t("profile.removeConnection")}
          danger
          onCancel={() => setSheet(null)}
          onConfirm={() => {
            setSheet(null);
            onRemoveConnection?.();
          }}
        />
      ) : null}
    </section>
  );
}
