/** Space (a building with a door) and event (a calendar) marks for mentions. */
export default function MentionIcon({ kind }: { kind: "space" | "event" | "project" }) {
  if (kind === "project") return (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <path d="M12 16l-4-4c3-6 7-8 12-8 0 5-2 9-8 12ZM9 11H5l-2 4h5m5 0v5l-4 1v-5m-4 2-2 3" />
      <circle cx="15" cy="9" r="1" />
    </svg>
  );
  return kind === "space" ? (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <path d="M3 10.5 12 4l9 6.5V20H3z" /><path d="M10 20v-5h4v5" />
    </svg>
  ) : (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <rect x="3.5" y="5" width="17" height="15" rx="2.5" /><path d="M3.5 10h17M8 3v4M16 3v4" />
    </svg>
  );
}
