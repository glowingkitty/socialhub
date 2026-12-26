/**
 * The pictures on top of the refined design's sheets (docs/ui/refined, `S4`): simple original
 * drawings made by this project's own code (docs/reports/media-inventory.md). Decoration only.
 */
import Lucide, { type LucideName } from "./Lucide";
import "./SheetArt.css";

const frame = { viewBox: "0 0 640 320", preserveAspectRatio: "xMidYMid slice", "aria-hidden": true } as const;

/** Post later: an evening sky. */
export function SkyArt() {
  return <svg {...frame} style={{ height: 180 }}>
    <defs><linearGradient id="sheet-sky" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stopColor="#2b2a63" /><stop offset=".6" stopColor="#a3527c" /><stop offset="1" stopColor="#e08a5b" /></linearGradient></defs>
    <rect width="640" height="320" fill="url(#sheet-sky)" />
    <circle cx="320" cy="210" r="62" fill="#ffd166" />
    <g fill="#ffffff"><circle cx="120" cy="60" r="4" /><circle cx="210" cy="96" r="3" /><circle cx="470" cy="50" r="4" /><circle cx="560" cy="110" r="3" /><circle cx="60" cy="130" r="3" /></g>
    <path d="M0 262C140 220 240 270 360 246S560 220 640 250V320H0Z" fill="#6b3a5e" />
  </svg>;
}

/** Poll: coloured bars. */
export function BarsArt() {
  return <svg {...frame} style={{ height: 170 }}>
    <rect width="640" height="320" fill="#24508f" />
    <rect x="150" y="130" width="70" height="210" rx="20" fill="#7fd6c2" />
    <rect x="240" y="70" width="70" height="270" rx="20" fill="#ffd166" />
    <rect x="330" y="170" width="70" height="170" rx="20" fill="#ff8fa3" />
    <rect x="420" y="110" width="70" height="230" rx="20" fill="#f6b18e" />
  </svg>;
}

/** Who can see it: teal stripes. */
export function StripesArt() {
  return <svg {...frame} style={{ height: 170 }}>
    <rect width="640" height="320" fill="#177a80" />
    <g stroke="#2b979c" strokeWidth="34">{Array.from({ length: 12 }, (_, i) => <path key={i} d={`M${i * 90 - 320} 340L${i * 90 + 20} -20`} />)}</g>
  </svg>;
}

/** The colour of the lockdown sheets. */
export const LOCKDOWN_TINT = "#24505c";

/** Lockdown mode: a shield with a closed eye. */
export function ShieldArt({ height = 150 }: { height?: number }) {
  return <div className="sheet-art" style={{ height, background: LOCKDOWN_TINT }} aria-hidden="true" data-art="shield">
    <svg viewBox="0 0 96 104" width="104" height="112">
      <path d="M48 4C60 13 74 17 88 18v32c0 26-17 41-40 50C25 91 8 76 8 50V18C22 17 36 13 48 4Z" fill="#16303a" stroke="#fff3e4" strokeWidth="5" strokeLinejoin="round" />
      <path d="M26 46c12 15 32 15 44 0M32 54l-6 8M48 58v10M64 54l6 8" fill="none" stroke="#f6b18e" strokeWidth="6" strokeLinecap="round" />
    </svg>
  </div>;
}

/** One large icon in a round field on the sheet's colour. */
export function IconArt({ name, height = 150, colour = LOCKDOWN_TINT }: { name: LucideName; height?: number; colour?: string }) {
  return <div className="sheet-art" style={{ height, background: colour }} aria-hidden="true" data-art={name}><span><Lucide name={name} size={50} /></span></div>;
}

/** The small map with its filled pin on the place button. */
export function MapArt() {
  return <svg viewBox="0 0 48 48" aria-hidden="true" data-art="place">
    <rect width="48" height="48" fill="#24707a" />
    <g stroke="#4a9aa4" fill="none"><path d="M-4 34C12 24 20 34 32 24S44 12 54 14" strokeWidth="5" /><path d="M12 -4L18 52M-4 12H52M36 -4L38 52" strokeWidth="2.5" /></g>
    <path d="M24 9c-6 0-10.5 4.5-10.5 10.3C13.5 27 24 36.5 24 36.5S34.5 27 34.5 19.3C34.5 13.5 30 9 24 9Z" fill="#f6b18e" /><circle cx="24" cy="19.5" r="4" fill="#3a1606" />
  </svg>;
}
