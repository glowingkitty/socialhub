/**
 * Guest and Plus: the switch for the new plans and the numbers
 * the overview compares. Off until every line is true: the overview must not promise a limit the
 * server doesn't keep yet. Native: SocialHubKit `GuestPlus.swift`.
 */
import { t } from "./i18n";
import type { LucideName } from "./design/generated/lucide";

/** Build switch; `VITE_SOCIALHUB_GUEST_PLUS=1` turns the new plans on. */
export const GUEST_PLUS = import.meta.env?.VITE_SOCIALHUB_GUEST_PLUS === "1";

/**
 * What the server does with a sent file. `limit`: deleted at the latest after the plan's days.
 * `delivered`: also as soon as everyone has it. Stays `limit` until that is true for everyone,
 * guests and people who only use a browser included.
 */
export type FileDeletion = "limit" | "delivered";
export const FILE_DELETION: FileDeletion = "limit";

export interface PlanNumber {
  id: string;
  icon: LucideName;
  label: string;
  guest: string;
  plus: string;
  /** The guest's bar against a full one for Plus, 0 to 1. */
  share: number;
}

export function planNumbers(): PlanNumber[] {
  return [
    { id: "devices", icon: "monitor-smartphone", label: t("billing.numberDevices"), guest: t("billing.numberDevicesGuest"), plus: t("billing.numberDevicesPlus"), share: 0.12 },
    { id: "group", icon: "users-round", label: t("billing.numberGroup"), guest: t("billing.numberCount", { count: 5 }), plus: t("billing.numberCount", { count: 50 }), share: 0.1 },
    { id: "posts", icon: "globe", label: t("billing.numberPosts"), guest: t("billing.numberCount", { count: 0 }), plus: t("billing.numberNoLimit"), share: 0 },
    { id: "photos", icon: "image", label: t("billing.numberPhotos"), guest: t("billing.numberCount", { count: 0 }), plus: t("billing.numberCount", { count: 45 }), share: 0 },
    { id: "file-size", icon: "file-up", label: t("billing.numberFileSize"), guest: t("billing.numberMegabytes", { count: 10 }), plus: t("billing.numberMegabytes", { count: 100 }), share: 0.1 },
    { id: "file-time", icon: "clock", label: t("billing.numberFileTime"), guest: t("billing.numberDays", { count: 7 }), plus: t("billing.numberDays", { count: 30 }), share: 0.23 },
    { id: "backup", icon: "cloud-upload", label: t("billing.numberBackup"), guest: t("billing.numberNo"), plus: t("billing.numberYes"), share: 0 },
  ];
}

/** The lines "Compare everything" adds. Never a storage number for posts and backup (owner, 1 January 2027). No bars: the values don't share one scale. */
export function moreNumbers(): Omit<PlanNumber, "share">[] {
  return [
    { id: "files", icon: "file-text", label: t("billing.moreFiles"), guest: t("billing.moreFilesGuest"), plus: t("billing.moreFilesPlus") },
    { id: "connect", icon: "qr-code", label: t("billing.moreConnect"), guest: t("billing.numberADay", { count: 20 }), plus: t("billing.numberADay", { count: 100 }) },
    { id: "requests", icon: "send", label: t("billing.moreRequests"), guest: t("billing.numberNo"), plus: t("billing.numberADay", { count: 20 }) },
    { id: "join", icon: "calendar-check", label: t("billing.moreJoin"), guest: t("billing.numberAWeek", { count: 3 }), plus: t("billing.numberNoLimit") },
    { id: "create", icon: "calendar-plus", label: t("billing.moreCreate"), guest: t("billing.numberNo"), plus: t("billing.moreCreatePlus") },
    { id: "communities", icon: "users", label: t("billing.moreCommunities"), guest: t("billing.numberNo"), plus: t("billing.numberYes") },
    { id: "met-posts", icon: "pencil", label: t("billing.moreMetPosts"), guest: t("billing.numberADay", { count: 3 }), plus: t("billing.moreMetPostsPlus") },
  ];
}
