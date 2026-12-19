/** Small original stroke glyphs for the profile's section headings, empty tabs and the Invite button. */
import type { ReactNode } from "react";
export type ProfileGlyph = "home" | "pin" | "cake" | "notes" | "posts" | "events" | "projects" | "mutual" | "invite" | "pencil";

const GLYPHS: Record<ProfileGlyph, ReactNode> = {
  home: <path d="M3 11l9-7 9 7M5 10v10h5v-6h4v6h5V10" />,
  pin: <><path d="M12 21s-6.5-5.6-6.5-11a6.5 6.5 0 0 1 13 0c0 5.4-6.5 11-6.5 11Z" /><circle cx="12" cy="10" r="2.4" /></>,
  cake: <path d="M4 20h16v-7H4zM4 16c2.7 0 2.7-1.5 4-1.5s1.3 1.5 4 1.5 2.7-1.5 4-1.5 1.3 1.5 4 1.5M12 13V9M12 5.5c.8.9.8 1.7 0 2.5-.8-.8-.8-1.6 0-2.5Z" />,
  notes: <path d="M6 3h9l4 4v14H6zM14 3v5h5M9 12h7M9 16h7" />,
  posts: <><path d="M4 5h16v14H4zM4 15l4-4 4 4 3-3 5 5" /><circle cx="9" cy="9.5" r="1.3" /></>,
  events: <path d="M4 6h16v14H4zM4 10h16M8 3v5M16 3v5" />,
  projects: <path d="M3 8h18v12H3zM9 8V5h6v3M3 13h18" />,
  mutual: <><circle cx="9" cy="8" r="3" /><circle cx="17" cy="9" r="2.4" /><path d="M3 19c.6-3 3-4.6 6-4.6s5.4 1.6 6 4.6M15.5 14.6c2.6-.3 4.8 1 5.5 4" /></>,
  invite: <><circle cx="9.5" cy="8" r="3.6" /><path d="M3 19.5c.7-3.4 3.3-5.3 6.5-5.3s5.8 1.9 6.5 5.3M18.5 7.5v6M15.5 10.5h6" /></>,
  pencil: <><path d="M4 20h4L19 9a2.8 2.8 0 0 0-4-4L4 16v4Z" /><path d="m13.5 6.5 4 4" /></>,
};

export default function Glyph({ name, size = 22 }: { name: ProfileGlyph; size?: number }) {
  return (
    <svg viewBox="0 0 24 24" width={size} height={size} fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true" data-glyph={name}>
      {GLYPHS[name]}
    </svg>
  );
}
