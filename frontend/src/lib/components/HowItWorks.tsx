import { useEffect, useRef, useState } from "react";
import { useGuestAccount } from "#lib/backend/guest";
import { closeHowItWorks } from "#lib/how-it-works";
import { loadNamespaces, t, useLanguage, type PlainMessageKey } from "#lib/i18n";
import BottomSheet from "./BottomSheet";
import GetTheApp from "./GetTheApp";
import Lucide, { type LucideName } from "./Lucide";
import RoundButton from "./RoundButton";
import chat from "./landing/chat.webp";
import event from "./landing/event.webp";
import person from "./landing/person.webp";
import posts from "./landing/posts.webp";
import project from "./landing/project.webp";
import share from "./landing/share.webp";
import space from "./landing/space.webp";
import "./HowItWorks.css";

/**
 * Every privacy line was checked against the running code on 26 Dec 2026 and only true ones are shown:
 * check again before adding or changing one. A topic without lines has no window yet.
 */
const TOPICS: { id: string; tint: string; picture: string; lines?: [LucideName, string][] }[] = [
  { id: "connect", tint: "#5a3326", picture: share, lines: [["lock", "connectOne"]] },
  { id: "met", tint: "#2c4a34", picture: person, lines: [["map-pin", "metOne"], ["lock", "metTwo"]] },
  { id: "chat", tint: "#4d2d1c", picture: chat, lines: [["lock", "chatOne"]] },
  { id: "events", tint: "#53305a", picture: event },
  { id: "spaces", tint: "#2a4766", picture: space },
  { id: "posts", tint: "#1f474c", picture: posts, lines: [["lock", "postsOne"], ["image", "postsTwo"]] },
  { id: "projects", tint: "#43367a", picture: project, lines: [["lock", "projectsOne"], ["globe", "projectsTwo"]] },
];
const text = (key: string) => t(`howItWorks.${key}` as PlainMessageKey);

export default function HowItWorks({ onClose = closeHowItWorks }: { onClose?: () => void }) {
  useLanguage();
  const guestAccount = useGuestAccount();
  const [open, setOpen] = useState<(typeof TOPICS)[number] | null>(null);
  const [ready, setReady] = useState(false);
  const layer = useRef<HTMLDivElement>(null);
  useEffect(() => { void loadNamespaces(["howItWorks"]).finally(() => setReady(true)); }, []);
  useEffect(() => {
    const opener = document.activeElement as HTMLElement | null;
    const root = document.documentElement, overflow = root.style.overflow;
    root.style.overflow = "hidden";
    return () => { root.style.overflow = overflow; opener?.focus?.({ preventScroll: true }); };
  }, []);
  useEffect(() => { if (ready) layer.current?.focus({ preventScroll: true }); }, [ready]);
  useEffect(() => {
    // Escape closes the open window first (it handles that itself), then the page.
    const key = (press: KeyboardEvent) => { if (press.key === "Escape" && !press.defaultPrevented && !open) onClose(); };
    document.addEventListener("keydown", key);
    return () => document.removeEventListener("keydown", key);
  }, [open, onClose]);
  if (!ready) return null;
  return (
    <div ref={layer} tabIndex={-1} className="how-layer" role="dialog" aria-modal="true" aria-labelledby="how-title" data-component="HowItWorks">
      <header className="how-top">
        <RoundButton icon="x" label={t("common.close")} size={48} iconSize={22} onClick={onClose} />
        <h1 id="how-title">{text("title")}</h1>
      </header>
      <main className="how-topics">
        {TOPICS.map((topic) => <article key={topic.id} data-topic={topic.id} style={{ background: `linear-gradient(to bottom, ${topic.tint}, #241b17)` }}>
          <div className="how-words">
            <h2>{text(`${topic.id}Title`)}</h2>
            <p>{text(`${topic.id}Body`)}</p>
            {topic.lines ? <button type="button" aria-haspopup="dialog" onClick={() => setOpen(topic)}><Lucide name="lock" size={17} />{text("private")}</button> : null}
          </div>
          <div className="how-screen"><img src={topic.picture} alt="" width={450} height={974} loading="lazy" decoding="async" draggable={false} /></div>
        </article>)}
        <GetTheApp />
        {guestAccount ? <section className="how-try">
          <h2>{text("tryTitle")}</h2>
          <button type="button" onClick={() => { onClose(); guestAccount("signup"); }}>{t("onboarding.signUp")}</button>
        </section> : null}
      </main>
      {open ? <BottomSheet className="how-private" heading={text(`${open.id}Privacy`)} onClose={() => setOpen(null)}>
        <div className="how-lines">
          {open.lines?.map(([icon, key]) => <p key={key}><span><Lucide name={icon} size={20} /></span>{text(key)}</p>)}
          <div className="how-server"><small>{text("serverSees")}</small><p>{text(`${open.id}Server`)}</p></div>
          <a href="/legal/privacy">{text("policy")}<Lucide name="chevron-right" size={18} /></a>
        </div>
      </BottomSheet> : null}
    </div>
  );
}
