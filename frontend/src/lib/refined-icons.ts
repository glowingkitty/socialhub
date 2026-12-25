/**
 * The refined design uses real Lucide icons (docs/ui/refined/icons). While its switch is on, the
 * app's own line glyphs show their Lucide counterpart, so screens keep naming icons as before.
 * A glyph without a counterpart in the design's set keeps its drawing.
 */
import type { LucideName } from "#lib/design/generated/lucide";
import type { ActionIconName } from "#lib/components/ActionIcon";
import type { ProfileGlyph } from "#lib/components/ProfileGlyphs";

export const GLYPH_ICONS: Partial<Record<ProfileGlyph, LucideName>> = {
  home: "house", pin: "map-pin", cake: "cake", notes: "text", posts: "layout-grid", events: "calendar", projects: "folder-kanban",
  mutual: "users", invite: "user-plus", pencil: "pencil", share: "share-2", link: "link", qr: "qr-code", send: "send",
  community: "heart-handshake", met: "map-pinned", chat: "message-circle", phone: "phone", camera: "camera", check: "check-check",
  mail: "mail", bell: "bell", server: "hard-drive", lock: "lock", scale: "scale",
};

export const ACTION_ICONS: Partial<Record<ActionIconName, LucideName>> = {
  here: "map-pin", lock: "lock", remind: "bell", delete: "trash-2", history: "history", edit: "pencil", paid: "credit-card",
  audience: "globe", report: "flag", block: "ban", chat: "message-circle", reply: "reply", summarize: "sparkles", more: "ellipsis",
  photo: "image", video: "video", navigate: "navigation", bookmark: "bookmark", star: "star", calendar: "calendar",
  "calendar-year": "calendar-days", shield: "shield-check", storage: "hard-drive", continue: "arrow-right", external: "external-link",
  yes: "check", no: "x", unsure: "circle-help", group: "users",
};

/** The icons above the sections of an opened person, event, space or project. */
export const SECTION_ICONS: Record<string, LucideName> = {
  Posts: "layout-grid", "About me": "user", "We both have met": "users", Events: "calendar", Projects: "folder-kanban",
  about: "sparkles", events: "calendar", communities: "heart-handshake", met: "map-pinned", people: "users", place: "map-pin", pictures: "image",
};
