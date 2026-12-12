/**
 * The photo editor's icons (owner, 30 Nov 2026: icon-based like standard photo editors, the same
 * look on web and Apple). Original line icons on a 24×24 grid; Apple uses the matching
 * SF Symbols (PhotoEditorView.swift): xmark, checkmark, arrow.counterclockwise, crop,
 * rotate.right, slider.horizontal.3, camera.filters, sun.max, circle.lefthalf.filled, drop,
 * thermometer.medium, level.
 */
import type { ReactNode } from "react";
import type { AspectPreset } from "#lib/photo-edit";

export type EditorIcon =
  | "cancel" | "done" | "reset" | "crop" | "rotate" | "adjust" | "filters"
  | "draw" | "fit" | "eraser" | "shapes" | "straighten" | "brightness" | "contrast" | "saturation" | "warmth";

const PATHS: Record<EditorIcon, ReactNode> = {
  fit: <path d="M4 9V4h5m6 0h5v5m0 6v5h-5m-6 0H4v-5" />,
  draw: <><path d="m4 20 1-5L16 4l4 4L9 19l-5 1Z" /><path d="m14 6 4 4" /></>,
  eraser: <><path d="m3 14 9-10a2 2 0 0 1 3 0l5 5a2 2 0 0 1 0 3l-7 8H8l-5-4a2 2 0 0 1 0-2Z" /><path d="m8 9 8 8m-3 3h8" /></>,
  shapes: <><rect x="3" y="3" width="10" height="10" rx="1" /><circle cx="15" cy="15" r="6" /></>,
  cancel: <path d="M6 6l12 12M18 6 6 18" />,
  done: <path d="m4.5 12.5 5 5 10-11" />,
  reset: <><path d="M4 12a8 8 0 1 0 2.3-5.7" /><path d="M4 4v5h5" /></>,
  crop: <><path d="M6 2v14a2 2 0 0 0 2 2h14" /><path d="M2 6h14a2 2 0 0 1 2 2v14" /></>,
  rotate: <><path d="M20 11a8 8 0 1 0-2.3 5.7" /><path d="M20 4v7h-7" /></>,
  adjust: <><path d="M4 7h9M17 7h3M4 17h3M11 17h9" /><circle cx="15" cy="7" r="2" /><circle cx="9" cy="17" r="2" /></>,
  filters: <><circle cx="9" cy="9" r="5" /><circle cx="15" cy="9" r="5" /><circle cx="12" cy="15" r="5" /></>,
  straighten: <><path d="M3 15 21 9" /><path d="M3 19h18" strokeDasharray="2 3" /></>,
  brightness: <><circle cx="12" cy="12" r="4" /><path d="M12 2v2M12 20v2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M2 12h2M20 12h2M4.9 19.1l1.4-1.4M17.7 6.3l1.4-1.4" /></>,
  contrast: <><circle cx="12" cy="12" r="9" /><path d="M12 3a9 9 0 0 1 0 18Z" fill="currentColor" /></>,
  saturation: <path d="M12 3s6 6.4 6 11a6 6 0 0 1-12 0c0-4.6 6-11 6-11Z" />,
  warmth: <><path d="M10 13.5V5a2 2 0 0 1 4 0v8.5a4 4 0 1 1-4 0Z" /><path d="M12 9v7" /></>,
};

export function EditorIconSvg({ name, size = 22 }: { name: EditorIcon; size?: number }) {
  return (
    <svg width={size} height={size} viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor"
      strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" data-editor-icon={name}>
      {PATHS[name]}
    </svg>
  );
}

/** Crop shapes drawn at their aspect ratio (Free: a dashed frame). */
export function AspectIcon({ aspect, size = 22 }: { aspect: AspectPreset; size?: number }) {
  const box = { free: [18, 14], square: [15, 15], "4:5": [13, 16], "16:9": [19, 11] }[aspect] ?? [16, 16];
  const [w, h] = box;
  return (
    <svg width={size} height={size} viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor"
      strokeWidth="2" strokeLinejoin="round" data-editor-icon={`aspect-${aspect}`}>
      <rect x={(24 - w) / 2} y={(24 - h) / 2} width={w} height={h} rx="1.5" strokeDasharray={aspect === "free" ? "3 2.5" : undefined} />
    </svg>
  );
}
