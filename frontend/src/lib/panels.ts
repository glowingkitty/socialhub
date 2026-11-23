import { observable } from "./store";
import { goto } from "./router";
export type Panel =
  | { kind: "share" }
  | { kind: "profile" | "event" | "space" | "chat" | "contact"; id: string };
export const panels = observable<{ selected: Panel | null }>({
  selected: null,
});
export function panelFromUrl(url: {
  searchParams: { get(name: string): string | null };
}): Panel | null {
  const value = url.searchParams.get("panel");
  if (value === "share") return { kind: "share" };
  const [, kind, id] = value?.match(/^([^:]+):(.+)$/) ?? [];
  if (id && ["profile", "event", "space", "chat", "contact"].includes(kind))
    return { kind: kind as "profile" | "event" | "space" | "chat" | "contact", id };
  const person = url.searchParams.get("person");
  return person ? { kind: "profile", id: person } : null;
}
// Commit each shallow history entry before rendering its selection. Otherwise a
// fast follow-up click or Back can run before goto has resolved its route intent.
let pendingNavigation: Promise<void> = Promise.resolve();
function navigate(selection: Panel | null) {
  const commit = async () => {
    if (typeof window === "undefined") {
      panels.selected = selection;
      return;
    }
    const url = new URL(window.location.href);
    url.searchParams.delete("person");
    if (selection) {
      url.searchParams.set(
        "panel",
        selection.kind === "share"
          ? "share"
          : `${selection.kind}:${selection.id}`,
      );
      if (selection.kind === "profile" && selection.id !== "me")
        url.searchParams.set("person", selection.id);
    } else url.searchParams.delete("panel");
    await goto(url, { state: {}, shallow: true, reset: false });
    panels.selected = panelFromUrl(new URL(window.location.href));
  };
  pendingNavigation = pendingNavigation.then(commit, commit);
  return pendingNavigation;
}
export function openPanel(panel: Panel) {
  return navigate(panel);
}
export function closePanel() {
  return navigate(null);
}
