/**
 * The "Learn more" explainer (owner, 23 Dec 2026; docs/specs/learn-more.md): one section per use
 * case with the real app UI, and one "Privacy" link per section that opens a short sheet.
 *
 * Accuracy rule: every statement on the page was checked against the code production ran on
 * 23 Dec 2026, and only what is live and proven by a test is claimed (docs/specs/learn-more.md).
 * When the code changes, re-check the claims. Docs: docs/specs/learn-more.md. Native reuse follows after the owner's feedback.
 */
import type { ProfileGlyph } from "./components/ProfileGlyphs";
import { goto } from "./router";

/**
 * The explainer is a layer over the app, never a start page (owner, 23 Dec 2026): `?about=1` on
 * the current address opens it, so the app underneath stays mounted and closing it returns to
 * exactly where the person was (same section, panel and scroll position).
 */
export const LEARN_MORE_PARAM = "about";
/** The old standalone address: App replaces it with the layer over the app's start. */
export const LEARN_MORE_PATH = "/learn-more";
export const isLearnMorePath = (pathname: string) => pathname.replace(/\/$/, "") === LEARN_MORE_PATH;
export const learnMoreOpen = (url: URL) => url.searchParams.get(LEARN_MORE_PARAM) === "1";
export function learnMoreHref(from: string | URL = location.href): string {
  const url = new URL(String(from), location.href);
  url.searchParams.set(LEARN_MORE_PARAM, "1");
  return url.pathname + url.search + url.hash;
}
/** Open the explainer over the current screen (header button, guest intro, Settings → About). */
export function openLearnMore() {
  if (learnMoreOpen(new URL(location.href))) return;
  void goto(learnMoreHref(), { reset: false, state: { learnMore: true } });
}
/** Close it: back to the entry that opened it, or drop the parameter when it was opened by link. */
export function closeLearnMore() {
  if ((history.state as { learnMore?: boolean } | null)?.learnMore) { history.back(); return; }
  const url = new URL(location.href);
  url.searchParams.delete(LEARN_MORE_PARAM);
  void goto(url.pathname + url.search + url.hash, { replace: true, reset: false });
}

/**
 * Code links (owner, 23 Dec 2026): always the current file on the main branch, never a line
 * number or a commit, so they don't go out of date. The visible text is plain words
 * ("See the code for chats"); `tests/unit/learn-more.spec.ts` fails when a linked file is gone.
 * The claims themselves were checked against the code production ran on 23 Dec 2026.
 */
export const REPOSITORY = "https://github.com/glowingkitty/socialhub";
export const BRANCH = "main";

/** What a link opens; each kind has its own plain-words label (`featurePrivacy.see<Kind>`). */
export type SourceKind = "code" | "app" | "table" | "doc" | "test" | "setup";
/** One link: a file or a folder (path ends in "/"), what it is, and its topic (`featurePrivacy.topic<Topic>`). */
export interface Source { path: string; kind: SourceKind; topic: string }

export function sourceUrl({ path }: Pick<Source, "path">): string {
  const kind = path.endsWith("/") ? "tree" : "blob";
  return `${REPOSITORY}/${kind}/${BRANCH}/${path.replace(/\/$/, "")}`;
}

import topicsFile from "./learn-more-topics.json" with { type: "json" };

/** A Learn more section and its privacy sheet (shared with Apple: learn-more-topics.json). */
export interface Topic {
  id: "connect" | "remember" | "chats" | "posts" | "events" | "spaces" | "projects";
  glyph: ProfileGlyph;
  /** Settings group the sheet's "More privacy" row opens (`/?settings=<group>`), if any. */
  setting: string | null;
  /** Cards of the full data list shown under "Technical details" (`featurePrivacy.data<Type>…`). */
  dataTypes: string[];
  sources: Source[];
  /** Files the sheet's claims rest on; a change fails the review check until the texts are reviewed. */
  depends: string[];
}

export const TOPICS: Topic[] = topicsFile.topics.map((topic) => ({
  ...topic,
  id: topic.id as Topic["id"],
  glyph: topic.glyph as ProfileGlyph,
  sources: topic.sources.map(([kind, path, name]) => ({ kind: kind as SourceKind, path, topic: name })),
}));
