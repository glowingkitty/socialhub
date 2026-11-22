import type { CSSProperties } from "react";
import "./CloseFriend.css";

/**
 * Close-friend highlight, shared by profiles, the People grid and map pins:
 * - `CLOSE_FRIEND_RING` on the round photo (or pin) draws a gold ring around it;
 * - `<CloseFriendBadge />` is the small star badge, placed by the parent (absolute);
 * - `closeFriendBadgeHtml()` is the same badge as an HTML string for Leaflet divIcons.
 * Works for SocialHub people and saved contacts alike (`contactPerson` carries the flag).
 */
export const CLOSE_FRIEND_RING = "close-friend-ring";

export function isCloseFriend(item: { closeFriend?: boolean } | null | undefined) {
  return item?.closeFriend === true;
}

const STAR = "M12 2.8l2.75 5.57 6.15.9-4.45 4.33 1.05 6.12L12 16.83l-5.5 2.89 1.05-6.12L3.1 9.27l6.15-.9z";

export function StarIcon({ filled = false, size = 24 }: { filled?: boolean; size?: number }) {
  return (
    <svg width={size} height={size} viewBox="0 0 24 24" aria-hidden="true" fill={filled ? "currentColor" : "none"} stroke="currentColor" strokeWidth="1.9" strokeLinejoin="round">
      <path d={STAR} />
    </svg>
  );
}

/** The star badge. Decorative by default (the ring/label already say it); pass a label to announce it. */
export function CloseFriendBadge({ size = 30, label, className = "" }: { size?: number; label?: string; className?: string }) {
  return (
    <span
      className={["close-friend-badge", className].filter(Boolean).join(" ")}
      style={{ "--badge-size": `${size}px` } as CSSProperties}
      role={label ? "img" : undefined}
      aria-label={label}
      aria-hidden={label ? undefined : true}
      title={label ?? "Close friend"}
    >
      <StarIcon filled size={Math.round(size * 0.58)} />
    </span>
  );
}

/** The badge as markup for non-React surfaces (Leaflet divIcon html). */
export function closeFriendBadgeHtml(size = 18) {
  const icon = Math.round(size * 0.58);
  return `<span class="close-friend-badge" aria-hidden="true" style="--badge-size:${size}px"><svg width="${icon}" height="${icon}" viewBox="0 0 24 24" fill="currentColor" stroke="currentColor" stroke-width="1.9" stroke-linejoin="round"><path d="${STAR}"/></svg></span>`;
}
