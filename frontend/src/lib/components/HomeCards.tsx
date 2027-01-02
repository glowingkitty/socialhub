/** The cards of Home (docs/specs/home.md): every card in a row is as high as the others. */
import { useEffect, useRef, useState, type MouseEvent, type ReactNode } from "react";
import { demo, notify } from "#lib/demo";
import { postMedia } from "#lib/demo-post-store";
import { call, join, message } from "#lib/home/actions";
import type { Card } from "#lib/home/core";
import { startOf } from "#lib/home/data";
import { hideFromHome, markSeen } from "#lib/home/state";
import { ago, chatLine, eventLine, firstName, names, spaceLine } from "#lib/home/texts";
import { formatDate, formatList } from "#lib/i18n/format";
import { t } from "#lib/i18n";
import { useItemPicture } from "#lib/item-picture";
import { avatarSrc, pictureSrc } from "#lib/media";
import { openPanel } from "#lib/panels";
import { postCreatedAt } from "#lib/post-time";
import type { Conversation, EventItem, Person, Post, SpaceItem } from "#lib/types";
import ActionsMenu from "./ActionsMenu";
import Lucide, { type LucideName } from "./Lucide";
import TypePicture from "./TypePicture";
import "./HomeCards.css";

export function HomeButton({ icon, children, tone = "primary", name, ...props }: {
  icon: LucideName; children: ReactNode; tone?: "primary" | "soft" | "chosen"; name?: string; onClick?: (event: MouseEvent) => void; disabled?: boolean;
}) {
  return <button type="button" className={`home-button ${tone}`} aria-label={name} {...props} onClick={(event) => { event.stopPropagation(); props.onClick?.(event); }}>
    <Lucide name={icon} size={19} stroke={2.2} /><span>{children}</span>
  </button>;
}

/** A suggestion's menu ("Not now", "Don't suggest again"): a long press or the right button, and its own button for the keyboard. */
export function Suggestion({ card, name, className, children, onOpen }: { card?: Card; name: string; className: string; children: ReactNode; onOpen?: () => void }) {
  const [menu, setMenu] = useState<{ x: number; y: number } | null>(null);
  const press = useRef<ReturnType<typeof setTimeout>>(undefined);
  const held = useRef(false);
  const more = useRef<HTMLButtonElement>(null);
  useEffect(() => () => clearTimeout(press.current), []);
  const open = (x: number, y: number) => { if (card) setMenu({ x, y }); };
  const hide = (forGood: boolean) => { void hideFromHome(card!.key, forGood).then(() => notify(t(forGood ? "home.hiddenForGood" : "home.hidden"))); };
  return <article className={className} data-home-card={card?.key} data-component="HomeCards"
    onClick={() => { if (held.current) { held.current = false; return; } onOpen?.(); }}
    onContextMenu={card ? (event) => { event.preventDefault(); open(event.clientX, event.clientY); } : undefined}
    onPointerDown={(event) => {
      held.current = false;
      if (!card || event.pointerType === "mouse" || (event.target as Element).closest("button")?.classList.contains("home-button")) return;
      const { clientX, clientY } = event;
      press.current = setTimeout(() => { held.current = true; open(clientX, clientY); }, 500);
    }}
    onPointerUp={() => clearTimeout(press.current)} onPointerCancel={() => clearTimeout(press.current)} onPointerMove={(event) => { if (Math.abs(event.movementX) + Math.abs(event.movementY) > 6) clearTimeout(press.current); }}>
    {children}
    {card ? <button ref={more} type="button" className="home-card-more" aria-label={t("home.a11yCardOptions", { name })} aria-haspopup="menu"
      onClick={(event) => { event.stopPropagation(); const box = event.currentTarget.getBoundingClientRect(); open(box.right, box.bottom); }}><Lucide name="ellipsis" size={20} /></button> : null}
    {menu ? <ActionsMenu label={t("home.a11yCardOptions", { name })} anchor={menu} opener={more.current} onClose={() => setMenu(null)} actions={[
      { id: "not-now", label: t("home.notNow"), icon: "remind", run: () => hide(false) },
      { id: "never", label: t("home.neverSuggest"), icon: "mute", run: () => hide(true) },
    ]} /> : null}
  </article>;
}

export const Face = ({ person, size }: { person: Person; size?: number }) => <img className="home-face" src={avatarSrc(person)} alt="" width={size} height={size} draggable={false} />;
const open = (kind: "profile" | "event" | "space" | "chat" | "post", id: string) => openPanel({ kind, id });

export function ItemPictureView({ item }: { item: EventItem | SpaceItem }) {
  const picture = useItemPicture(item);
  return <span className="home-picture" aria-hidden="true">{picture.src ? <img src={picture.src} alt="" onError={picture.onError} draggable={false} /> : <TypePicture type={picture.type} />}</span>;
}

/** Two small ones side by side on a phone. */
export function PersonTile({ person, line, card }: { person: Person; line: string; card?: Card }) {
  return <Suggestion card={card} name={firstName(person)} className="home-tile" onOpen={() => open("profile", person.id)}>
    <Face person={person} />
    <button type="button" className="home-words" onClick={(event) => { event.stopPropagation(); open("profile", person.id); }}><strong>{firstName(person)}</strong><span>{line}</span></button>
  </Suggestion>;
}

const CHAT_WORDS = { ask_first: "home.askFirst", say_hi: "home.sayHi", reply: "home.reply" } as const;
/** One person, large: Call, Video and the chat button, always the three. */
export function PersonCard({ person, line, card }: { person: Person; line: string; card: Card }) {
  const name = firstName(person);
  const chatFirst = card.chat_first;
  return <Suggestion card={card} name={name} className="home-card person" onOpen={() => open("profile", person.id)}>
    <Face person={person} />
    <div className="home-person-foot">
      <button type="button" className="home-words large" onClick={(event) => { event.stopPropagation(); open("profile", person.id); }}><strong>{name}</strong><span>{line}</span></button>
      <div className="home-actions">
        <HomeButton icon="phone" tone={chatFirst ? "soft" : "primary"} name={t("home.a11yCall", { name })} onClick={() => call(person, "audio")}>{t("home.call")}</HomeButton>
        <HomeButton icon="video" tone="soft" name={t("home.a11yVideo", { name })} onClick={() => call(person, "video")}>{t("home.video")}</HomeButton>
        <HomeButton icon="message-circle" tone={chatFirst ? "primary" : "soft"} onClick={() => message(person)}>{t(CHAT_WORDS[card.chat_button ?? "say_hi"])}</HomeButton>
      </div>
    </div>
  </Suggestion>;
}

/** The people of yours who go, else how many go. */
function Going({ event, people }: { event: EventItem; people: string[] }) {
  const known = people.flatMap((id) => demo.people.find((person) => person.id === id) ?? []).slice(0, 3);
  const count = event.rsvp?.going ?? 0;
  return <span className="home-going">{known.length ? <><span className="home-faces">{known.map((person) => <Face key={person.id} person={person} size={28} />)}</span><span>{names(known.map(({ id }) => id)).join(", ")}</span></>
    : count ? <span>{t("home.peopleGoing", { count })}</span> : null}</span>;
}
export function EventCard({ event, people = [], card, guest }: { event: EventItem; people?: string[]; card?: Card; guest: boolean }) {
  const at = startOf(event) ?? 0;
  return <Suggestion card={event.going ? undefined : card} name={event.title} className="home-card event" onOpen={() => open("event", event.id)}>
    <ItemPictureView item={event} />
    <div className="home-event-head">
      <span className="home-date" aria-hidden="true"><span>{formatDate(at, { month: "short" })}</span><strong>{formatDate(at, { day: "numeric" })}</strong></span>
      <button type="button" className="home-words" onClick={(click) => { click.stopPropagation(); open("event", event.id); }}><strong>{event.title}</strong><span><span className="sr-only">{formatDate(at, { day: "numeric", month: "long" })}, </span>{eventLine(event, false)}</span></button>
    </div>
    <div className="home-event-foot">
      <Going event={event} people={people} />
      {event.going ? <HomeButton icon="check" tone="chosen" onClick={() => open("event", event.id)}>{t("home.going")}</HomeButton>
        : <HomeButton icon="calendar-plus" onClick={() => void join(event, guest)}>{t("home.join")}</HomeButton>}
    </div>
  </Suggestion>;
}
/** An event or a place in one line. */
export function ItemRow({ item, line, card }: { item: EventItem | SpaceItem; line: string; card?: Card }) {
  const show = () => open("attendees" in item ? "event" : "space", item.id);
  return <Suggestion card={card} name={item.title} className="home-row" onOpen={show}>
    <ItemPictureView item={item} />
    <button type="button" className="home-words" onClick={(event) => { event.stopPropagation(); show(); }}><strong>{item.title}</strong><span>{line}</span></button>
  </Suggestion>;
}
export function SpaceCard({ space, now }: { space: SpaceItem; now: number }) {
  return <Suggestion name={space.title} className="home-card event" onOpen={() => open("space", space.id)}>
    <ItemPictureView item={space} />
    <div className="home-event-head"><button type="button" className="home-words" onClick={(event) => { event.stopPropagation(); open("space", space.id); }}><strong>{space.title}</strong><span>{spaceLine(space, now)}</span></button></div>
  </Suggestion>;
}

/** Up to three chats: who wrote and when, never what. */
export function ChatsCard({ chats, now }: { chats: { chat: Conversation; waiting: boolean }[]; now: number }) {
  return <article className="home-card chats" data-component="HomeCards">
    {chats.map(({ chat, waiting }) => {
      const people = chat.personIds.flatMap((id) => demo.people.find((person) => person.id === id) ?? []);
      const name = chat.group ? chat.title : people[0] ? firstName(people[0]) : chat.title;
      return <div key={chat.id} className="home-chat" onClick={() => open("chat", chat.id)}>
        {chat.group ? <span className="home-group-face" aria-hidden="true">{people.slice(0, 4).map((person) => <Face key={person.id} person={person} />)}</span> : people[0] ? <Face person={people[0]} size={52} /> : null}
        <span className="home-words"><strong>{name}</strong><span>{chatLine(chat, now)}</span></span>
        <button type="button" className={waiting ? "home-reply waiting" : "home-reply"} aria-label={t("home.a11yReplyTo", { name })} onClick={(event) => { event.stopPropagation(); open("chat", chat.id); }}><Lucide name="reply" size={22} /></button>
      </div>;
    })}
  </article>;
}

export function PostPicture({ post }: { post: Post }) {
  const media = postMedia(post)[0];
  const src = media?.feed ?? media?.thumbnail ?? (post.image ? pictureSrc(`post/${post.id}`, post.image) : undefined);
  return src ? <img className="home-post-picture" src={src} alt={post.imageAlt ?? ""} draggable={false} /> : null;
}
export function PostCard({ post, author, card, now }: { post: Post; author: Person; card: Card; now: number }) {
  const node = useRef<HTMLDivElement>(null);
  useEffect(() => {
    // "Seen" means most of it was on screen: it isn't picked again later. No time is measured.
    if (!node.current || typeof IntersectionObserver === "undefined") return;
    const observer = new IntersectionObserver((entries) => { if (entries.some((entry) => entry.intersectionRatio >= 0.6)) { markSeen(post.id); observer.disconnect(); } }, { threshold: 0.6 });
    observer.observe(node.current);
    return () => observer.disconnect();
  }, [post.id]);
  const at = postCreatedAt(post) ?? now;
  return <Suggestion card={card} name={firstName(author)} className="home-card post" onOpen={() => open("post", post.id)}>
    <div ref={node} className="home-post-body">
      <div className="home-post-head"><Face person={author} size={44} /><button type="button" className="home-words" onClick={(event) => { event.stopPropagation(); open("profile", author.id); }}><strong>{firstName(author)}</strong><span>{ago(at, now)}</span></button></div>
      <p>{post.text}</p>
      <PostPicture post={post} />
    </div>
  </Suggestion>;
}

/** A warm card with one thing to do. */
export function ActionCard({ icon, art, title, note, action, tone = "warm" }: {
  icon?: LucideName; art?: ReactNode; title: string; note: string; action: { icon: LucideName; label: string; run: () => void }; tone?: "warm" | "private";
}) {
  return <article className={`home-card action ${tone}`} data-component="HomeCards">
    {art ?? <span className="home-action-icon" aria-hidden="true"><Lucide name={icon!} size={34} /></span>}
    <h3>{title}</h3><p>{note}</p>
    <HomeButton icon={action.icon} onClick={action.run}>{action.label}</HomeButton>
  </article>;
}
/** The initials people bring along: shapes in our colours, no logos of other apps. */
export const PeopleArt = () => <span className="home-people-art" aria-hidden="true">{(["user", "users", "smartphone", "book-user"] as const).map((name) => <span key={name}><Lucide name={name} size={24} /></span>)}</span>;

export function MoreRow({ pictures, title, line, onOpen }: { pictures: ReactNode[]; title: string; line: string; onOpen: () => void }) {
  return <button type="button" className="home-more-row" onClick={onOpen} data-component="HomeCards">
    <span className="home-more-pictures" aria-hidden="true">{pictures.slice(0, 3).map((picture, index) => <span key={index}>{picture}</span>)}</span>
    <span className="home-words"><strong>{title}</strong>{line ? <span>{line}</span> : null}</span>
    <Lucide name="chevron-right" size={20} />
  </button>;
}
export const listNames = (people: Person[]) => formatList(people.map(firstName));
