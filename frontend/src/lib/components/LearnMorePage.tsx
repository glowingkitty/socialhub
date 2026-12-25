/**
 * "Learn more" (owner, 23 Dec 2026; docs/specs/learn-more.md): a layer over the app, opened only
 * from the header's info button (also guest screen, Settings → About), never a start page. One
 * section per use case, in the order people meet them, each with the real app UI (invented sample
 * people, lib/learn-more-samples.ts), a headline, one sentence and one quiet "Privacy" link. The
 * link opens a bottom sheet for just that topic: what we process, who can see it, more privacy
 * (with the setting), what we can't protect against, and technical details one level deeper.
 * Sections and sheets come from lib/learn-more-topics.json, shared with the Apple app.
 * Closing returns to exactly where the person was: the app stays mounted underneath.
 */
import { useEffect, useRef, useState, type ReactNode } from "react";
import QRCode from "qrcode";
import { REAL_BACKEND } from "#lib/backend/mode";
import { useGuestAccount } from "#lib/backend/guest";
import { loadNamespaces, t, useLanguage, type MessageKey } from "#lib/i18n";
import { TOPICS, closeLearnMore, sourceUrl, type Source, type Topic } from "#lib/learn-more";
import {
  SAMPLE_CALL, SAMPLE_EVENT, SAMPLE_MEETING, SAMPLE_MESSAGES, SAMPLE_PEOPLE, SAMPLE_POST, SAMPLE_PROJECT, SAMPLE_SPACE,
} from "#lib/learn-more-samples";
import { goto } from "#lib/router";
import BottomSheet from "./BottomSheet";
import CallLine from "./CallLine";
import ChatStart from "./ChatStart";
import GatheringCard from "./GatheringCard";
import HereNow from "./HereNow";
import MessageBubble from "./MessageBubble";
import PostCard from "./PostCard";
import ProfileCard from "./ProfileCard";
import ProjectCard from "./ProjectCard";
import Glyph from "./ProfileGlyphs";
import SectionHeader from "./SectionHeader";
import "./LearnMorePage.css";

type Translate = (key: MessageKey, values?: Record<string, string>) => string;
/** Keys built from the topics file: the catalogs have every one of them (unit test). */
const lm = (key: string, values?: Record<string, string>) => (t as Translate)(`learnMore.${key}` as MessageKey, values);
const fp = (key: string, values?: Record<string, string>) => (t as Translate)(`featurePrivacy.${key}` as MessageKey, values);
const cap = (id: string) => id[0].toUpperCase() + id.slice(1);

const KIND_LABEL = { code: "seeCode", app: "seeApp", table: "seeTable", doc: "seeDoc", test: "seeTest", setup: "seeSetup" } as const;
export const sourceLabel = (source: Source) => fp(KIND_LABEL[source.kind], { topic: fp(`topic${source.topic}`) });

const noop = () => {};

/** A QR code like the one on the Share screen, for an invented sample address (no real token). */
function SampleQr({ name }: { name: string }) {
  const [src, setSrc] = useState("");
  useEffect(() => {
    let live = true;
    void QRCode.toDataURL("https://example.org/sample-connect-code", { width: 220, margin: 1, errorCorrectionLevel: "M", color: { dark: "#000000", light: "#ffffff" } })
      .then((image) => { if (live) setSrc(image); });
    return () => { live = false; };
  }, []);
  return (
    <div className="lm-qr">
      {src ? <img src={src} alt="" width={180} height={180} /> : <span className="lm-qr-blank" />}
      <strong>{name}</strong>
    </div>
  );
}

/** The real app UI for each use case, with invented sample people. */
function Screen({ id }: { id: Topic["id"] }) {
  const { mia, ole, ana, kai } = SAMPLE_PEOPLE;
  switch (id) {
    case "connect": return <div className="lm-pair">
      <SampleQr name={mia.name} />
      <ProfileCard person={ole} onOpen={noop} compact firstNameOnly />
    </div>;
    case "remember": return <ChatStart name={mia.name} avatar={mia.avatar} profileHref="#" meeting={SAMPLE_MEETING} encryption={{ postQuantum: true }} />;
    case "chats": return <div className="lm-chat">
      {SAMPLE_MESSAGES.map(({ message, own }) => <MessageBubble key={message.id} message={message} own={own} authorName={own ? undefined : mia.name} />)}
      <CallLine message={SAMPLE_CALL} />
    </div>;
    case "posts": return <PostCard post={SAMPLE_POST} author={ana} onAuthor={noop} />;
    case "events": return <GatheringCard kind="event" item={SAMPLE_EVENT} onOpen={noop} />;
    case "spaces": return <HereNow kind="space" place={SAMPLE_SPACE.title} people={[{ ...ana, met: true }, { ...ole, met: false }, { ...kai, met: false }]} onOpen={noop} />;
    case "projects": return <ProjectCard project={SAMPLE_PROJECT} onOpen={noop} />;
  }
}

function Row({ glyph, label, children }: { glyph: Parameters<typeof Glyph>[0]["name"]; label: string; children: ReactNode }) {
  return (
    <li className="lm-row">
      <span className="lm-row-icon" aria-hidden="true"><Glyph name={glyph} size={22} /></span>
      <div><h3>{label}</h3>{children}</div>
    </li>
  );
}

/** One topic's privacy: about five scannable rows, technical details one level deeper. */
function PrivacySheet({ topic, onClose, onSetting }: { topic: Topic; onClose: () => void; onSetting: (group: string) => void }) {
  return (
    <BottomSheet className="lm-sheet" heading={lm("privacyOf", { topic: lm(`${topic.id}Title`) })} onClose={onClose} data-topic={topic.id}>
      <ul className="lm-rows">
        <Row glyph="server" label={fp("processRow")}><p>{fp(`${topic.id}Process`)}</p></Row>
        <Row glyph="eye" label={fp("whoRow")}><p>{fp(`${topic.id}Who`)}</p></Row>
        <Row glyph="lock" label={fp("moreRow")}>
          <p>{fp(`${topic.id}More`)}</p>
          {topic.setting ? <button type="button" className="button outline lm-setting" onClick={() => onSetting(topic.setting!)}>{fp("openSetting")}</button> : null}
        </Row>
        <Row glyph="alert" label={fp("limitRow")}><p>{fp(`${topic.id}Limit`)}</p></Row>
      </ul>
      <details className="lm-technical">
        <summary><Glyph name="code" size={20} />{fp("technical")}</summary>
        <ul className="lm-sources">
          {topic.sources.map((source) => (
            <li key={`${source.kind}:${source.path}:${source.topic}`}>
              <a href={sourceUrl(source)} target="_blank" rel="noreferrer">{sourceLabel(source)}</a>
            </li>
          ))}
        </ul>
        <h4>{fp("dataList")}</h4>
        {topic.dataTypes.map((type) => {
          const key = `data${cap(type)}`;
          return (
            <dl key={type} className="lm-data" data-type={type}>
              <dt className="lm-data-title">{fp(`${key}Title`)}</dt>
              <dd><strong>{fp("dataWhoLabel")}:</strong> {fp(`${key}Who`)}</dd>
              <dd><strong>{fp("dataWhereLabel")}:</strong> {fp(`${key}Where`)}</dd>
              <dd><strong>{fp("dataServerLabel")}:</strong> {fp(`${key}Server`)}</dd>
            </dl>
          );
        })}
      </details>
    </BottomSheet>
  );
}

export default function LearnMorePage({ onClose }: { onClose?: () => void }) {
  useLanguage();
  useEffect(() => { void loadNamespaces(["learnMore", "featurePrivacy"]); }, []);
  const closeButton = useRef<HTMLButtonElement>(null);
  const [open, setOpen] = useState<Topic | null>(null);
  const guestAccount = useGuestAccount();
  const back = onClose ?? closeLearnMore;
  useEffect(() => {
    const opener = document.activeElement as HTMLElement | null;
    closeButton.current?.focus({ preventScroll: true });
    const root = document.documentElement, overflow = root.style.overflow;
    root.style.overflow = "hidden";
    return () => { root.style.overflow = overflow; opener?.focus?.({ preventScroll: true }); };
  }, []);
  useEffect(() => {
    // Escape closes the open sheet first (the sheet handles it), then the page.
    const key = (event: KeyboardEvent) => { if (event.key === "Escape" && !event.defaultPrevented && !open) back(); };
    document.addEventListener("keydown", key);
    return () => document.removeEventListener("keydown", key);
  }, [open, back]);
  const primary = guestAccount
    ? { label: lm("tryIt"), run: () => { back(); guestAccount("signup"); } }
    : { label: REAL_BACKEND ? lm("backToApp") : lm("openApp"), run: back };
  const openSetting = (group: string) => {
    setOpen(null);
    void goto(`/?settings=${encodeURIComponent(group)}`);
  };

  return (
    <div className="learn-more-layer" role="dialog" aria-modal="true" aria-labelledby="lm-hero-title" data-component="LearnMorePage">
      <main className="learn-more">
        <div className="lm-top">
          <button type="button" ref={closeButton} className="button lm-back" onClick={back} aria-label={lm("a11yBack")}>
            <svg viewBox="0 0 24 24" width="20" height="20" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round"><path d="M6 6l12 12M18 6L6 18" /></svg>
            <span>{lm("back")}</span>
          </button>
        </div>
        <header className="lm-hero">
          <p className="lm-eyebrow">{lm("eyebrow")}</p>
          <h1 id="lm-hero-title">{lm("heroTitle")}</h1>
          <p className="lm-lead">{lm("heroLead")}</p>
          <button type="button" className="button primary lm-cta" onClick={primary.run}>{primary.label}</button>
        </header>

        {TOPICS.map((topic) => (
          <section key={topic.id} className="lm-use" id={`lm-${topic.id}`} data-use={topic.id} aria-labelledby={`lm-${topic.id}-title`}>
            <div className="lm-use-text">
              <SectionHeader glyph={topic.glyph} id={`lm-${topic.id}-title`} level={2} size="large">{lm(`${topic.id}Title`)}</SectionHeader>
              <p>{lm(`${topic.id}Body`)}</p>
              <button type="button" className="lm-privacy-link" aria-haspopup="dialog" onClick={() => setOpen(topic)}>
                <Glyph name="lock" size={16} />{lm("privacy")}
              </button>
            </div>
            <figure className="lm-screen" aria-label={lm("sampleBadge")}>
              <span className="lm-sample">{lm("sampleBadge")}</span>
              <div className="lm-screen-stage" inert aria-hidden="true"><Screen id={topic.id} /></div>
            </figure>
          </section>
        ))}

        <section className="lm-final" aria-labelledby="lm-final-title">
          <h2 id="lm-final-title">{lm("finalTitle")}</h2>
          <p>{lm("finalBody")}</p>
          <button type="button" className="button primary lm-cta" onClick={primary.run}>{primary.label}</button>
        </section>
      </main>
      {open ? <PrivacySheet topic={open} onClose={() => setOpen(null)} onSetting={openSetting} /> : null}
    </div>
  );
}
