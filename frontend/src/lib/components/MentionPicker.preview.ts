import type { MentionCandidate } from "#lib/chat-mentions";

const space = (id: string, name: string, detail: string, badge?: string): MentionCandidate =>
  ({ mention: { kind: "space", id, name, area: detail.split(" · ").at(-1) }, mine: !!badge, past: false, badge, detail });
const event = (id: string, name: string, detail: string, badge?: string, past = false): MentionCandidate =>
  ({ mention: { kind: "event", id, name, startsAt: "2026-12-11T18:00:00Z" }, mine: !!badge && !past, past, badge, detail });

export default {
  id: "mention-preview",
  query: "",
  active: 0,
  spaces: [
    space("studio", "The Open Studio", "Art community · Neukölln, Berlin", "Saved"),
    space("xhain", "xHain Hack & Makespace", "Hack & makespace · Grünberger Straße 16, Berlin", "Been there"),
    space("garden", "Neighbourhood Garden", "Community garden · Kreuzberg, Berlin"),
  ],
  events: [
    event("drawing-circle", "Sunday Drawing Circle", "Sun, 13 Dec, 15:00 · The Open Studio", "Going"),
    event("community-supper", "A Table for Everyone", "Thu, 17 Dec, 19:00 · Common Ground Café"),
    event("lantern", "Lantern Walk", "Sat, 21 Nov, 17:00 · Neighbourhood Garden", "Ended", true),
  ],
  onPick: () => {},
  onHover: () => {},
};
export const variants = {
  empty: { id: "mention-preview", query: "zzz", active: 0, spaces: [], events: [], onPick: () => {}, onHover: () => {} },
};
