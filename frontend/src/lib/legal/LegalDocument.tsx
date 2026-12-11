/**
 * Imprint, Terms of Use, Privacy Policy and Community Guidelines pages. The text is the canonical markdown in docs/legal,
 * copied here by scripts/sync-legal.sh. The renderer supports exactly what those drafts use:
 * #/##/### headings, paragraphs, "-" lists, **bold** and [links](url).
 *
 * The documents are English only (not machine translated; docs/i18n.md "Legal texts"): in another
 * UI language the viewer says so (`legal.englishOnlyNote`). A reviewed translation placed next to
 * the English file as `<name>.<lang>.md` (`terms-of-use.de.md`) is picked automatically.
 * Apple counterpart: apple/SocialHub/Sources/Features/Guest/LegalDocumentView.swift.
 */
import { Fragment, useEffect, useRef, useState, type ReactNode } from "react";
import { DEFAULT_LANGUAGE, t, useLanguage } from "#lib/i18n";
import Modal from "#lib/Modal";
import terms from "./terms-of-use.md?raw";
import privacy from "./privacy-policy.md?raw";
import guidelines from "./community-guidelines.md?raw";
import imprint from "./imprint.md?raw";
import "./LegalDocument.css";

export type LegalDoc = "imprint" | "terms" | "privacy" | "guidelines";
/** Menu and footer order. */
export const LEGAL_DOCS: readonly LegalDoc[] = ["imprint", "terms", "privacy", "guidelines"];
export const LEGAL_TEXT: Record<LegalDoc, string> = { imprint, terms, privacy, guidelines };
/** Titles in the UI language (getters: read at render time, never at import). */
export const LEGAL_TITLE: Readonly<Record<LegalDoc, string>> = {
  get imprint() { return t("legal.imprint"); },
  get terms() { return t("legal.terms"); },
  get privacy() { return t("legal.privacy"); },
  get guidelines() { return t("legal.guidelines"); },
};
/** File names of the bundled English documents. */
const LEGAL_FILE: Record<LegalDoc, string> = { imprint: "imprint", terms: "terms-of-use", privacy: "privacy-policy", guidelines: "community-guidelines" };
/** Reviewed translations (`<name>.<lang>.md`), each loaded on first use. None exist yet. */
const TRANSLATIONS = import.meta.glob<string>("./*.*.md", { query: "?raw", import: "default" });
const translated: Record<string, string> = {};

/** The document in the UI language when a reviewed translation exists, else English (`lang` says which). */
function useLegalText(doc: LegalDoc): { text: string; lang: string } {
  const lang = useLanguage();
  const path = `./${LEGAL_FILE[doc]}.${lang}.md`;
  const load = lang !== DEFAULT_LANGUAGE ? TRANSLATIONS[path] : undefined;
  const [, setLoaded] = useState(0);
  useEffect(() => {
    if (!load || translated[path] !== undefined) return;
    let active = true;
    load().then((text) => {
      translated[path] = text;
      if (active) setLoaded((n) => n + 1);
    }, () => {});
    return () => { active = false; };
  }, [path]);
  const text = load ? translated[path] : undefined;
  return text !== undefined ? { text, lang } : { text: LEGAL_TEXT[doc], lang: DEFAULT_LANGUAGE };
}
export const legalHref = (doc: LegalDoc) => `/legal/${doc}`;
export function legalDocFromPath(pathname: string): LegalDoc | null {
  const match = pathname.match(/^\/legal\/(imprint|terms|privacy|guidelines)\/?$/);
  return match ? (match[1] as LegalDoc) : null;
}

function inline(text: string, key: string): ReactNode[] {
  const out: ReactNode[] = [];
  const pattern = /\*\*(.+?)\*\*|\[([^\]]+)\]\(([^)\s]+)\)/g;
  let last = 0;
  let match: RegExpExecArray | null;
  while ((match = pattern.exec(text))) {
    if (match.index > last) out.push(text.slice(last, match.index));
    if (match[1] !== undefined) out.push(<strong key={`${key}-${match.index}`}>{match[1]}</strong>);
    else {
      const href = match[3];
      const internal = href.startsWith("/") || href.startsWith("#");
      const safe = internal || /^(https?:|mailto:)/.test(href);
      out.push(safe ? <a key={`${key}-${match.index}`} href={href} {...(internal ? {} : { target: "_blank", rel: "noreferrer" })}>{match[2]}</a> : match[2]);
    }
    last = pattern.lastIndex;
  }
  if (last < text.length) out.push(text.slice(last));
  return out;
}

/** "Harassment and bullying." → "harassment-and-bullying" (heading and rule anchors). */
export const slug = (text: string) => text.toLowerCase().replace(/\*\*/g, "").replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "");

/**
 * Where each moderation category is explained in the Community Guidelines. Statements of reasons
 * link to `/legal/guidelines#<category>`; the page and the dialog resolve these to the section.
 */
const GUIDELINE_SECTIONS: Record<string, string> = {
  harassment: "harassment-and-bullying",
  hate: "hate",
  violence: "threats-and-violence",
  threat: "threats-and-violence",
  sexual: "nudity-and-sexual-content",
  child_safety: "sexual-content-involving-minors",
  self_harm: "self-harm",
  disinformation: "obvious-disinformation",
  toxic: "toxic-content",
  illegal: "illegal-content-and-trade",
  privacy: "other-people-s-private-images-and-data",
  spam: "ads-and-spam",
  strikes: "strikes",
  appeals: "reasons-and-appeals",
  rules: "the-same-rules-for-everyone-and-everything",
};
/** The guideline section id for a category (or a `#category` hash). */
export function guidelineSection(category: string | undefined | null) {
  const key = (category ?? "").replace(/^.*#/, "");
  return GUIDELINE_SECTIONS[key] ?? (key && key !== "none" ? key : GUIDELINE_SECTIONS.rules);
}
function scrollToSection(root: ParentNode | null, section: string | undefined) {
  if (!section || !root) return;
  const target = root.querySelector<HTMLElement>(`[id="${CSS.escape(guidelineSection(section))}"]`);
  target?.scrollIntoView({ block: "start" });
  target?.setAttribute("data-highlight", "");
}

export function renderMarkdown(source: string): ReactNode {
  const blocks: ReactNode[] = [];
  let paragraph: string[] = [];
  let list: string[] = [];
  const flush = () => {
    const key = `b${blocks.length}`;
    if (paragraph.length) blocks.push(<p key={key}>{inline(paragraph.join(" "), key)}</p>);
    else if (list.length) blocks.push(<ul key={key}>{list.map((item, index) => {
      // Rules that start with a bold name ("**Hate.**") get an anchor of that name.
      const lead = item.match(/^\*\*(.+?)\*\*/)?.[1];
      return <li key={index} id={lead ? slug(lead) : undefined}>{inline(item, `${key}-${index}`)}</li>;
    })}</ul>);
    paragraph = [];
    list = [];
  };
  for (const raw of source.split(/\r?\n/)) {
    const line = raw.trimEnd();
    const heading = line.match(/^(#{1,3})\s+(.*)$/);
    if (!line.trim()) {
      flush();
    } else if (heading) {
      flush();
      const key = `h${blocks.length}`;
      const level = heading[1].length;
      const content = inline(heading[2], key);
      const id = slug(heading[2]);
      blocks.push(level === 1 ? <h1 key={key} id={id}>{content}</h1> : level === 2 ? <h2 key={key} id={id}>{content}</h2> : <h3 key={key} id={id}>{content}</h3>);
    } else if (/^\s*-\s+/.test(line)) {
      if (paragraph.length) flush();
      list.push(line.replace(/^\s*-\s+/, ""));
    } else if (list.length && /^\s+/.test(raw)) {
      list[list.length - 1] += ` ${line.trim()}`;
    } else {
      if (list.length) flush();
      paragraph.push(line.trim());
    }
  }
  flush();
  return <Fragment>{blocks}</Fragment>;
}

export function LegalArticle({ doc }: { doc: LegalDoc }) {
  const ui = useLanguage();
  const { text, lang } = useLegalText(doc);
  return (
    <>
      {lang !== ui ? <p className="legal-language-note" role="note" data-legal-note>{t("legal.englishOnlyNote")}</p> : null}
      <article className="legal-document" aria-label={LEGAL_TITLE[doc]} data-legal={doc} lang={lang !== ui ? lang : undefined}>{renderMarkdown(text)}</article>
    </>
  );
}

/** Standalone page at /legal/imprint, /legal/terms, /legal/privacy and /legal/guidelines. */
export function LegalPage({ doc }: { doc: LegalDoc }) {
  useLanguage();
  const page = useRef<HTMLElement>(null);
  // `/legal/guidelines#harassment`: the section that category is explained in.
  useEffect(() => { if (location.hash) scrollToSection(page.current, decodeURIComponent(location.hash.slice(1))); }, []);
  return (
    <main className="legal-page" ref={page}>
      <nav className="legal-nav" aria-label={t("legal.a11yLegalNav")}>
        <a href="/#people" className="legal-back">{t("legal.backToApp")}</a>
        {LEGAL_DOCS.filter((other) => other !== doc).map((other) => (
          <a key={other} href={legalHref(other)}>{LEGAL_TITLE[other]}</a>
        ))}
      </nav>
      <LegalArticle doc={doc} />
    </main>
  );
}

/** The same text over the current screen (from the consent sheet or the settings menu). */
export function LegalDialog({ doc, onClose, section }: { doc: LegalDoc; onClose: () => void; /** A category or section to open at. */ section?: string }) {
  useLanguage();
  const dialog = useRef<HTMLDivElement>(null);
  useEffect(() => { scrollToSection(dialog.current?.closest("dialog") ?? null, section); }, [section]);
  return (
    <Modal className="legal-dialog" aria-label={LEGAL_TITLE[doc]} onClose={onClose}>
      <div ref={dialog} hidden />
      <div className="legal-dialog-bar">
        <a href={`${legalHref(doc)}${section ? `#${guidelineSection(section)}` : ""}`} target="_blank" rel="noreferrer">{t("legal.openAsPage")}</a>
        <button type="button" className="legal-close" aria-label={t("legal.a11yCloseDoc", { title: LEGAL_TITLE[doc] })} onClick={onClose}>
          <svg width="16" height="16" viewBox="0 0 20 20" aria-hidden="true"><path d="m5 5 10 10M15 5 5 15" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" /></svg>
        </button>
      </div>
      <LegalArticle doc={doc} />
    </Modal>
  );
}

/** Links to all four documents (settings menu, consent sheet, landing footer). */
export function LegalLinks({ onOpen, className = "legal-links", label }: { onOpen?: (doc: LegalDoc) => void; className?: string; label?: string }) {
  useLanguage();
  label ??= t("legal.a11yLegalNav");
  return (
    <nav className={className} aria-label={label}>
      {LEGAL_DOCS.map((doc) => (
        <a key={doc} href={legalHref(doc)} data-legal-link={doc} onClick={onOpen ? (event) => { event.preventDefault(); onOpen(doc); } : undefined}>{LEGAL_TITLE[doc]}</a>
      ))}
    </nav>
  );
}
