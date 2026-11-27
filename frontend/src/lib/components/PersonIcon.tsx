/**
 * Generic "your profile" glyph shown when there is no profile photo: a head and shoulders
 * silhouette drawn for SocialHub (original artwork, listed in docs/reports/media-inventory.md).
 * It fills its box and follows `currentColor`, like the other icons.
 */
export default function PersonIcon({ size, className }: { size?: number; className?: string }) {
  return (
    <svg
      className={["person-icon", className].filter(Boolean).join(" ")}
      width={size}
      height={size}
      viewBox="0 0 64 64"
      aria-hidden="true"
      focusable="false"
      data-component="PersonIcon"
    >
      <circle cx="32" cy="24" r="11" fill="currentColor" />
      <path d="M12 54c1.8-10.6 10.2-17 20-17s18.2 6.4 20 17c.3 1.7-1 3-2.7 3H14.7c-1.7 0-3-1.3-2.7-3Z" fill="currentColor" />
    </svg>
  );
}
