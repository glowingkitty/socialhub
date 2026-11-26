import { shortPostId } from "./post-share-route";
import type { Person } from "./types";
import { observable } from "./store";
import { goto } from "./router";
import { ownPostTarget } from "./own-post-route";
export type Panel =
  | { kind: "share" }
  | { kind: "profile" | "event" | "space" | "chat" | "contact" | "post" | "project"; id: string };
export const panels = observable<{ selected: Panel | null; publicProfiles: Record<string, Person> }>({
  selected: null,
  publicProfiles: {},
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
    if (selection) {
      url.searchParams.set("panel", encodePanel(selection));
      if (selection.kind === "profile" && selection.id !== "me")
        url.searchParams.set("person", selection.id);
    } else url.searchParams.delete("panel");
    await goto(url, { state: {}, shallow: true, reset: false });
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
