/** Small original stroke glyphs for the profile's section headings, empty tabs and the Invite button. */
import type { ReactNode } from "react";
export type ProfileGlyph = "home" | "pin" | "cake" | "notes" | "posts" | "events" | "projects" | "mutual" | "invite" | "pencil" | "share" | "link" | "qr" | "send" | "community" | "met";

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
  share: <><circle cx="6" cy="12" r="2.6" /><circle cx="18" cy="6" r="2.6" /><circle cx="18" cy="18" r="2.6" /><path d="m8.3 10.8 7.4-3.6M8.3 13.2l7.4 3.6" /></>,
  link: <path d="M10 14a4 4 0 0 0 5.7 0l3-3a4 4 0 0 0-5.7-5.7l-1 1M14 10a4 4 0 0 0-5.7 0l-3 3A4 4 0 0 0 11 18.7l1-1" />,
  qr: <path d="M4 4h6v6H4zM14 4h6v6h-6zM4 14h6v6H4zM14 14h3v3h-3zM20 14v3M14 20h3M20 20h0" />,
  send: <path d="M21 3 10 14M21 3l-7 18-4-7-7-4z" />,
  community: <><circle cx="12" cy="7" r="3" /><circle cx="5.5" cy="10" r="2.2" /><circle cx="18.5" cy="10" r="2.2" /><path d="M6.5 20c.4-3.4 2.6-5.2 5.5-5.2s5.1 1.8 5.5 5.2M2.5 17c.3-2 1.5-3.2 3-3.4M21.5 17c-.3-2-1.5-3.2-3-3.4" /></>,
  met: <path d="M12 20s-7-4.4-7-10a4 4 0 0 1 7-2.5A4 4 0 0 1 19 10c0 5.6-7 10-7 10Z" />,
  pencil: <><path d="M4 20h4L19 9a2.8 2.8 0 0 0-4-4L4 16v4Z" /><path d="m13.5 6.5 4 4" /></>,
};

export default function Glyph({ name, size = 22 }: { name: ProfileGlyph; size?: number }) {
  return (
    <svg viewBox="0 0 24 24" width={size} height={size} fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true" data-glyph={name}>
      {GLYPHS[name]}
    </svg>
  );
}
