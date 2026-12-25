import { REFINED } from "#lib/refined";
import { ACTION_ICONS } from "#lib/refined-icons";
import Lucide from "./Lucide";

const paths = {
  unread: <path d="M4 6h16v12H4zM4 7l8 6 8-6" />,
  pin: <path d="M14 3l7 7-3 1-4 4 1 5-2 1-4-5-5 5-1-1 5-5-5-4 1-2 5 1 4-4z" />,
  // Check-ins (docs/specs/check-ins.md): a place marker, leaving, and "only you".
  here: <><path d="M12 21s-7-6.1-7-11a7 7 0 0 1 14 0c0 4.9-7 11-7 11z" /><circle cx="12" cy="10" r="2.5" /></>,
  leave: <path d="M14 4h5v16h-5M10 8l-4 4 4 4M6 12h10" />,
  lock: <><rect x="5" y="11" width="14" height="9" rx="2" /><path d="M8 11V8a4 4 0 0 1 8 0v3" /></>,
  remind: <path d="M12 21a2 2 0 0 0 2-2h-4a2 2 0 0 0 2 2zM18 16V11a6 6 0 0 0-12 0v5l-2 2h16z" />,
  archive: <path d="M3 4h18v4H3zM5 8v12h14V8M10 12h4" />,
  delete: <path d="M4 7h16M9 7V4h6v3M6 7l1 13h10l1-13M10 11v6M14 11v6" />,
  mute: <path d="M11 5 6 9H3v6h3l5 4zM16 9l6 6M22 9l-6 6" />,
  history: <><path d="M3 11a9 9 0 1 1 2.6 7.4M3 5v6h6" /><path d="M12 7v5l3 2" /></>,
  edit: <path d="M4 20l5-1 11-11-4-4L5 15zM14 6l4 4" />,
  paid: <><rect x="3" y="6" width="18" height="12" rx="2" /><path d="M3 10h18m-14 4h3" /></>,
  audience: <><circle cx="12" cy="12" r="9" /><ellipse cx="12" cy="12" rx="4" ry="9" /><path d="M3 12h18" /></>,
  unlink: <path d="M10 7l2-2a5 5 0 0 1 7 7l-2 2m-3 3-2 2a5 5 0 0 1-7-7l2-2m-3-6 16 16" />,
  download: <path d="M12 3v12m-5-5 5 5 5-5M4 16v4h16v-4" />,
  report: <path d="M5 22V3h14l-3 5 3 5H5" />,
  block: <><circle cx="12" cy="12" r="9" /><path d="M6 6l12 12" /></>,
  chat: <path d="M20 17H9l-5 3V5h16zM8 9h8m-8 4h5" />,
  reply: <path d="M9 7 4 12l5 5M4 12h10a6 6 0 0 1 6 6v1" />,
  copy: <path d="M11 8h6a3 3 0 0 1 3 3v6a3 3 0 0 1-3 3h-6a3 3 0 0 1-3-3v-6a3 3 0 0 1 3-3zM16 8V6a2 2 0 0 0-2-2H6a2 2 0 0 0-2 2v8a2 2 0 0 0 2 2h2" />,
  unpin: <path d="M14 3l7 7-3 1-4 4 1 5-2 1-4-5-5 5-1-1 5-5-5-4 1-2 5 1 4-4zM3 3l18 18" />,
  forward: <path d="M15 7l5 5-5 5M20 12H10a6 6 0 0 0-6 6v1" />,
  select: <><circle cx="12" cy="12" r="8.5" /><path d="m8.5 12 2.5 2.5 4.5-5" /></>,
  "select-text": <path d="M5 5h14M5 5v3m14-3v3M5 19h14M5 19v-3m14 3v-3M8 9h8m-4 0v6" />,
  speak: <path d="M11 5 6 9H3v6h3l5 4zm4 4a4 4 0 0 1 0 6m3-9a8 8 0 0 1 0 12" />,
  summarize: <path d="M10 4.5 11.6 9.4 16.5 11l-4.9 1.6L10 17.5l-1.6-4.9L3.5 11l4.9-1.6L10 4.5Zm8-2 .8 2.2L21 5.5l-2.2.8L18 8.5l-.8-2.2L15 5.5l2.2-.8L18 2.5Z" />,
  more: <path d="M4.5 12h1m6 0h1m6 0h1" />,
  photo: <><rect x="3" y="5" width="18" height="14" rx="2" /><circle cx="9" cy="10" r="2" /><path d="m21 16-5-5-9 8" /></>,
  video: <><rect x="3" y="6" width="13" height="12" rx="2" /><path d="m16 10 5-3v10l-5-3" /></>,
  navigate: <path d="m3 10 18-7-7 18-3-8-8-3z" />,
  bookmark: <path d="M6 4h12v17l-6-4-6 4z" />,
  star: <path d="m12 3.5 2.6 5.3 5.9.9-4.3 4.1 1 5.8-5.2-2.8-5.2 2.8 1-5.8L3.5 9.7l5.9-.9z" />,
  calendar: <><rect x="3" y="5" width="18" height="16" rx="2" /><path d="M3 10h18M8 3v4m8-4v4" /></>,
  "calendar-year": <><rect x="3" y="5" width="18" height="16" rx="2" /><path d="M3 10h18M8 3v4m8-4v4M7 14h10M7 17h10" /></>,
  shield: <path d="M12 3 4 6v6c0 5 3.5 8 8 9 4.5-1 8-4 8-9V6zM9 12l2 2 4-4" />,
  storage: <><ellipse cx="12" cy="6" rx="8" ry="3" /><path d="M4 6v12c0 1.7 3.6 3 8 3s8-1.3 8-3V6M4 12c0 1.7 3.6 3 8 3s8-1.3 8-3" /></>,
  continue: <path d="M5 12h14m-5-5 5 5-5 5" />,
  external: <path d="M14 4h6v6M20 4l-9 9M18 14v6H4V6h6" />,
  yes: <path d="m5 12.5 4.5 4.5L19 7.5" />,
  no: <path d="M6 6l12 12M18 6 6 18" />,
  unsure: <><circle cx="12" cy="12" r="9" /><path d="M9.5 9.5a2.5 2.5 0 1 1 3.5 2.3c-.7.3-1 .9-1 1.7M12 17h.01" /></>,
  group: <><circle cx="9" cy="8" r="3" /><path d="M3 20v-3a4 4 0 0 1 4-4h4a4 4 0 0 1 4 4v3M16 5a3 3 0 0 1 0 6m5 9v-3a4 4 0 0 0-3-4" /></>,
};

export type ActionIconName = keyof typeof paths;

export default function ActionIcon({ name, size = 20 }: { name: ActionIconName; size?: number }) {
  const refined = REFINED && ACTION_ICONS[name];
  if (refined) return <Lucide name={refined} size={size} data-action-icon={name} />;
  return <svg viewBox="0 0 24 24" width={size} height={size} aria-hidden="true" fill="none"
    stroke="currentColor" strokeWidth="1.8" strokeLinejoin="round" strokeLinecap="round" data-action-icon={name}>
    {paths[name]}
  </svg>;
}
