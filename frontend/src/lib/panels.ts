import { shortPostId } from "./post-share-route";
import { profileSharePath } from "./profile-share-route";
import type { Person, Section } from "./types";
import { sectionForUrl, sectionHref } from "./navigation";
import { observable } from "./store";
import { goto } from "./router";
import { ownPostTarget } from "./own-post-route";
import { rememberPaneBehind } from "./pane-snapshots";
import { t, type MessageKey as AnyMessageKey, type MessageParams } from "#lib/i18n";
/** A message key without placeholders. */
type MessageKey = { [K in AnyMessageKey]: MessageParams[K] extends undefined ? K : never }[AnyMessageKey];
export type Panel =
  | { kind: "share" }
  | { kind: "profile" | "event" | "space" | "chat" | "contact" | "post" | "project"; id: string };
export const panels = observable<{ selected: Panel | null }>({
  selected: null,
});
function parsePanel(value: string | null): Panel | null {
  if (value === "share") return { kind: "share" };
  const [, kind, id] = value?.match(/^([^:]+):(.+)$/) ?? [];
  if (id && ["profile", "event", "space", "chat", "contact", "post", "project"].includes(kind))
    return { kind: kind as Exclude<Panel, { kind: "share" }>["kind"], id };
  return null;
}

export function panelFromUrl(url: {
  pathname?: string;
  searchParams: URLSearchParams;
}): Panel | null {
  if (url.pathname && ownPostTarget({ pathname: url.pathname, searchParams: url.searchParams })) return { kind: "profile", id: "me" };
  const id = url.pathname && shortPostId(url.pathname);
  if (id) return { kind: "post", id };
  const panel = parsePanel(url.searchParams.get("panel"));
  if (panel) return panel;
  const person = url.searchParams.get("person");
  return person ? { kind: "profile", id: person } : null;
}
const encodePanel = (panel: Panel) => panel.kind === "share" ? "share" : `${panel.kind}:${panel.id}`;

/**
 * Back follows the real navigation history (owner request, 29 Nov 2026): a panel opened inside
 * the app records how deep it sits (`appDepth`) and what the screen it came from is called
 * (`backLabel`), so Back returns to exactly that screen (Share opened from your profile returns
 * to your profile). A panel opened by a deep link has no in-app entry behind it and falls back
 * to its parent (`from`) or the section. The Apple app mirrors this in `AppModel.back()`.
 */
type HistoryState = { appDepth?: number; backLabel?: string; tabPaneOwner?: Section };
const tabDetails = new Map<Section, URL>();

/** Switch the list while keeping each tab's detail history. On wide screens an empty tab can
 * show the pane from another tab, with Back and Close acting on the tab that owns it. */
export function switchTab(section: Section, palette: string, wide: boolean, scrollRootToTop: () => void) {
  const current = new URL(location.href);
  const leaving = sectionForUrl(current);
  const owner = historyState().tabPaneOwner ?? leaving;
  const hasDetail = panelFromUrl(current) !== null;
  const root = sectionHref(section, {
    url: current, palette, preservePanel: false, query: { comments: null },
  });
  if (leaving === section) {
    tabDetails.delete(section);
    if (!hasDetail) {
      scrollRootToTop();
      return;
    }
    // A wide pane can be borrowed from another tab. Reset only the active tab.
    if (owner !== section) tabDetails.set(owner, current);
    void goto(root, { replace: true, reset: false });
    return;
  }
  if (hasDetail) tabDetails.set(owner, current);
  else tabDetails.delete(owner);

  const saved = tabDetails.get(section);
  const detail = saved ?? (wide && hasDetail ? current : undefined);
  const url = new URL(root, current);
  if (detail) {
    if (ownPostTarget(detail) || shortPostId(detail.pathname)) url.pathname = detail.pathname;
    for (const key of ["panel", "person", "from", "comments"])
      for (const value of detail.searchParams.getAll(key)) url.searchParams.append(key, value);
  }
  // An entry reached through a tab switch cannot use history.back() to close its pane:
  // the preceding browser entry is on another tab. The URL still carries its panel parents.
  void goto(url, {
    reset: false,
    state: detail ? { tabPaneOwner: saved ? section : owner } satisfies HistoryState : {},
  });
}
const SECTION_LABELS: Record<Section, MessageKey> = {
  home: "common.home", people: "common.people", posts: "common.posts", events: "common.events", spaces: "common.spaces", chats: "common.chats", add_contact: "shell.sectionAddContact", profile: "common.profile",
};
const KIND_LABELS: Record<Panel["kind"], MessageKey> = {
  share: "common.share", profile: "common.profile", event: "shell.kindEvent", space: "shell.kindSpace", chat: "shell.kindChat", contact: "shell.kindContact", post: "shell.kindPost", project: "shell.kindProjects",
};
let nameOf: (panel: Panel) => string | undefined = () => undefined;
/** The shell names people (and anything else it knows) for back labels. */
export function setPanelNamer(namer: (panel: Panel) => string | undefined) { nameOf = namer; }
/** What a URL shows, as a back-button label ("Posts", "Profile", "Lena"). */
export function screenLabel(url: URL): string {
  const panel = panelFromUrl(url);
  if (panel) return nameOf(panel) ?? t(KIND_LABELS[panel.kind]);
  // The Spaces list's address still says #communities: the section names itself, never the address.
  return t(SECTION_LABELS[sectionForUrl(url)]);
}
const historyState = (): HistoryState => (typeof history === "undefined" ? {} : (history.state as HistoryState | null) ?? {});
/** The label of the screen Back returns to, when the open panel was opened inside the app. */
export function historyBackLabel(): string | undefined {
  const state = historyState();
  if (state.appDepth && state.appDepth > 0) return state.backLabel;
  if (!state.tabPaneOwner) return undefined;
  const parent = parsePanel(new URL(location.href).searchParams.getAll("from").at(-1) ?? null);
  if (parent) return nameOf(parent) ?? t(KIND_LABELS[parent.kind]);
  const label = SECTION_LABELS[state.tabPaneOwner === "profile" ? "people" : state.tabPaneOwner];
  return label && t(label);
}
// Commit each shallow history entry before rendering its selection. Otherwise a
// fast follow-up click or Back can run before goto has resolved its route intent.
let pendingNavigation: Promise<void> = Promise.resolve();
function navigate(next: Panel | null, preserveParent = false) {
  const commit = async () => {
    if (typeof window === "undefined") {
      panels.selected = next;
      return;
    }
    const url = new URL(window.location.href);
    const current = panelFromUrl(url);
    if (ownPostTarget(url)) {
      if (!next && history.state?.ownPostBack) {
        history.back();
        return;
      }
      url.pathname = "/";
      url.searchParams.delete("comments");
      if (!url.hash) url.hash = "posts";
    }
    if (shortPostId(url.pathname)) {
      url.pathname = "/";
      if (!url.hash) url.hash = "posts";
    }
    // A shared profile link (/u/…, lib/profile-share.ts) lands in People.
    if (profileSharePath(url.pathname)) {
      url.pathname = "/";
      if (!url.hash) url.hash = "people";
    }
    // Back: an in-app entry sits behind this panel, so return to exactly that screen.
    const behind = historyState();
    if (!next && (behind.appDepth ?? 0) > 0) {
      const back = new Promise<void>((resolve) => addEventListener("popstate", () => resolve(), { once: true }));
      history.back();
      await back;
      panels.selected = panelFromUrl(new URL(window.location.href));
      return;
    }
    const from = new URL(window.location.href);
    const parents = url.searchParams.getAll("from");
    url.searchParams.delete("from");
    let selection = next;
    if (!next) {
      selection = parsePanel(parents.pop() ?? null);
    } else if (preserveParent && current) {
      if (encodePanel(current) === encodePanel(next)) return;
      parents.push(encodePanel(current));
    } else {
      parents.length = 0;
    }
    for (const parent of parents) url.searchParams.append("from", parent);
    url.searchParams.delete("person");
    url.searchParams.delete("message");
    if (selection) {
      url.searchParams.set("panel", encodePanel(selection));
      if (selection.kind === "profile" && selection.id !== "me")
        url.searchParams.set("person", selection.id);
    } else url.searchParams.delete("panel");
    // Opening a panel inside the app records the way back; a fallback close (deep link) does not.
    const state: HistoryState = next
      ? { appDepth: (behind.appDepth ?? 0) + 1, backLabel: screenLabel(from) }
      : { tabPaneOwner: behind.tabPaneOwner };
    if (!next && behind.tabPaneOwner) {
      if (selection) tabDetails.set(behind.tabPaneOwner, url);
      else tabDetails.delete(behind.tabPaneOwner);
    }
    // The page this one opens over, for the back swipe to show behind it (lib/edge-swipe.ts).
    if (state.appDepth) rememberPaneBehind(state.appDepth);
    await goto(url, { state, shallow: true, reset: false, replace: !next && !!behind.tabPaneOwner });
    panels.selected = panelFromUrl(new URL(window.location.href));
  };
  pendingNavigation = pendingNavigation.then(commit, commit);
  return pendingNavigation;
}
export function openPanel(panel: Panel, { preserveParent = false } = {}) {
  return navigate(panel, preserveParent);
}
export function closePanel() {
  return navigate(null);
}
