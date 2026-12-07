/**
 * Group invite links (docs/specs/group-invite-links.md): `/g/<token>#k=<secret>`.
 *
 * The token names the group's current link (the server keeps only its hash). The secret in the
 * fragment, which browsers never send to a server, opens the group's preview (name and photo) and
 * makes the join request's proof; members' devices check that proof before one of them adds the
 * new device to the end-to-end encrypted group.
 *
 * `captureGroupInvite` runs first thing on page load: it keeps the link in memory (and this tab's
 * sessionStorage, so a reload while joining keeps it) and replaces the address with Chats, so the
 * secret never stays in the address bar, history, a bookmark or a screenshot.
 */
import { observable } from "./store";

const PATH = /^\/g\/([A-Za-z0-9_-]{43})\/?$/;
const KEY = /^[A-Za-z0-9_-]{43}$/;
const STORAGE = "socialhub-group-invite";

export interface GroupInvite {
  token: string;
  key: string;
}
/** A group's link as its admins see it. */
export interface GroupInviteLink extends GroupInvite {
  version: number;
  /** ISO time, or null when it never expires. */
  expiresAt: string | null;
  /** Most people who can join through it, or null for no limit. */
  maxJoins: number | null;
  /** People who asked to join through this link so far. */
  joins: number;
  active: boolean;
  /** "Approve each person who joins" (default) instead of "Anyone with the link can join". */
  approval: boolean;
}
/** What a join waits for: an admin's approval, room in a full group, or a member's device. */
export type JoinWaiting = "approval" | "room" | "device";
/** Someone asking to join through the link, as admins see it (the name is end-to-end encrypted). */
export interface GroupJoinRequest {
  id: string;
  personId: string;
  name: string;
  guest: boolean;
  approved: boolean;
}
/** What the link shows before joining. */
export interface GroupInvitePreview {
  chatId: string;
  name: string;
  /** An image URL (object URL or data URL), or "" for the generated avatar. */
  photo: string;
  members: number;
  member: boolean;
  full: boolean;
  /** An admin approves each person who joins. */
  approval: boolean;
  /** Most members (20). */
  capacity: number;
}

/** A new link works for 30 days unless the admin picks another expiry (owner, 6 Dec 2026). */
export const DEFAULT_EXPIRY_DAYS = 30;
/** Expiry choices (days; 0 = never). */
export const EXPIRY_CHOICES = [
  { days: 1, label: "1 day" },
  { days: 7, label: "7 days" },
  { days: 30, label: "30 days" },
  { days: 0, label: "Never" },
] as const;
/** Most-joins choices (0 = no limit). */
export const MAX_JOIN_CHOICES = [0, 10, 25, 50, 100] as const;

export const groupInvite = observable({ link: null as GroupInvite | null });

export function parseGroupInvite(pathname: string, hash: string): GroupInvite | null {
  const match = PATH.exec(pathname);
  if (!match) return null;
  const key = new URLSearchParams(hash.replace(/^#/, "")).get("k") ?? "";
  return KEY.test(key) ? { token: match[1], key } : null;
}

export const groupInviteUrl = (link: GroupInvite, origin = location.origin) =>
  `${origin}/g/${link.token}#k=${link.key}`;

/** Read and strip a group invite link from the current address (call once at startup). */
export function captureGroupInvite(location: Location = window.location, history: History = window.history): GroupInvite | null {
  const link = parseGroupInvite(location.pathname, location.hash);
  if (link) {
    try {
      history.replaceState(history.state, "", "/#chats");
    } catch {
    }
    const meta = document.createElement("meta");
    meta.name = "referrer";
    meta.content = "no-referrer";
    document.head.append(meta);
    try {
      sessionStorage.setItem(STORAGE, JSON.stringify(link));
    } catch {
    }
    groupInvite.link = link;
    return link;
  }
  try {
    const saved = JSON.parse(sessionStorage.getItem(STORAGE) ?? "null") as GroupInvite | null;
    if (saved && PATH.test(`/g/${saved.token}`) && KEY.test(saved.key)) groupInvite.link = { token: saved.token, key: saved.key };
  } catch {
  }
  return groupInvite.link;
}

/** Done with the link (joined, dismissed or not working). */
export function clearGroupInvite() {
  groupInvite.link = null;
  try {
    sessionStorage.removeItem(STORAGE);
  } catch {
  }
}

/** "Expires in 6 days", "Expires today", "Never expires", "Expired". */
export function expiryText(expiresAt: string | null, now = new Date()): string {
  if (!expiresAt) return "Never expires";
  const ms = new Date(expiresAt).getTime() - now.getTime();
  if (ms <= 0) return "Expired";
  const days = Math.floor(ms / 86_400_000);
  if (days < 1) return "Expires today";
  return days === 1 ? "Expires tomorrow" : `Expires in ${days} days`;
}

/** The message for a link that doesn't work (server error codes). */
export function inviteProblem(error: unknown): string | null {
  const message = String((error as Error)?.message ?? error);
  if (/group_link_expired/.test(message)) return "This invite link has expired. Ask an admin of the group for a new one.";
  if (/group_link_unavailable|invalid_group_link|\bgone\b/.test(message)) return "This invite link doesn’t work anymore. It was reset or turned off by an admin. Ask them for a new one.";
  if (/group_link_full/.test(message)) return "This invite link has reached its limit of people who can join. Ask an admin for a new one.";
  if (/group_full/.test(message)) return "Group is full (20/20). Ask an admin to make room.";
  if (/removed_from_group/.test(message)) return "An admin removed you from this group, so the link can’t add you again.";
  if (/declined/.test(message)) return "An admin of the group declined your request to join.";
  if (/refused/.test(message)) return "This invite link couldn’t be checked. Ask an admin of the group for a new one.";
  if (/group_join_rate_limited|group_link_rate_limited|group_link_busy/.test(message)) return "Too many people are joining right now. Try again in a few minutes.";
  return null;
}
