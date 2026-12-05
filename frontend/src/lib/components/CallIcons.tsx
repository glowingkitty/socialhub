/** Original line icons for calls (24×24, currentColor; docs/reports/media-inventory.md). */
export type CallIconName = "phone" | "hangup" | "mic" | "micOff" | "minimize" | "lock" | "relay" | "video" | "videoOff" | "flip" | "screen" | "plus" | "minus" | "fit" | "more" | "transcribe";

const PATHS: Record<CallIconName, string> = {
  phone: "M6.6 3.5h2.6l1.4 4.1-2 1.5a11.5 11.5 0 0 0 6.3 6.3l1.5-2 4.1 1.4v2.6a2 2 0 0 1-2.2 2A16.4 16.4 0 0 1 4.6 5.7a2 2 0 0 1 2-2.2Z",
  hangup: "M3.3 14.6c4.9-4.4 12.5-4.4 17.4 0l-1.6 2.6-3.6-.9-.4-2.4a8.6 8.6 0 0 0-6.2 0l-.4 2.4-3.6.9Z",
  mic: "M12 3.5a3 3 0 0 1 3 3v5a3 3 0 0 1-6 0v-5a3 3 0 0 1 3-3ZM6 11.5a6 6 0 0 0 12 0M12 17.5v3M9 20.5h6",
  micOff: "M15 10V6.5a3 3 0 0 0-5.6-1.5M9 9.5v2a3 3 0 0 0 4.6 2.5M6 11.5a6 6 0 0 0 9.6 4.8M18 11.5a6 6 0 0 1-.5 2.4M12 17.5v3M9 20.5h6M4 4l16 16",
  minimize: "M6 9.5l6 6 6-6",
  lock: "M7.5 10.5V8a4.5 4.5 0 0 1 9 0v2.5M6 10.5h12v9.5H6zM12 14v2.5",
  relay: "M4 12h4l2-5 4 10 2-5h4",
  video: "M3.5 7.5h11a1.5 1.5 0 0 1 1.5 1.5v6a1.5 1.5 0 0 1-1.5 1.5h-11A1.5 1.5 0 0 1 2 15V9a1.5 1.5 0 0 1 1.5-1.5ZM16 10.5l5-3v9l-5-3",
  videoOff: "M3.5 7.5h11a1.5 1.5 0 0 1 1.5 1.5v6a1.5 1.5 0 0 1-1.5 1.5h-11A1.5 1.5 0 0 1 2 15V9a1.5 1.5 0 0 1 1.5-1.5ZM16 10.5l5-3v9l-5-3M3 4l17 17",
  flip: "M4 9a8 8 0 0 1 14-3l2 2M20 4v4h-4M20 15a8 8 0 0 1-14 3l-2-2M4 20v-4h4",
  screen: "M3.5 4.5h17v11h-17zM9 19.5h6M12 15.5v4M12 12.5v-5M9.5 10 12 7.5 14.5 10",
  plus: "M12 5v14M5 12h14",
  minus: "M5 12h14",
  fit: "M4 9V4h5M20 9V4h-5M4 15v5h5M20 15v5h-5",
  // A speech bubble with lines of text (call transcription).
  transcribe: "M4.5 5h15a1 1 0 0 1 1 1v9a1 1 0 0 1-1 1H10l-4.5 3.5V16h-1a1 1 0 0 1-1-1V6a1 1 0 0 1 1-1ZM7.5 9h9M7.5 12h6",
  more: "M4.4 12a1.6 1.6 0 1 0 3.2 0a1.6 1.6 0 1 0-3.2 0M10.4 12a1.6 1.6 0 1 0 3.2 0a1.6 1.6 0 1 0-3.2 0M16.4 12a1.6 1.6 0 1 0 3.2 0a1.6 1.6 0 1 0-3.2 0",
};

export default function CallIcon({ name, size = 24 }: { name: CallIconName; size?: number }) {
  const filled = name === "phone" || name === "hangup" || name === "more";
  return (
    <svg className="call-icon" viewBox="0 0 24 24" width={size} height={size} aria-hidden="true" focusable="false">
      <path
        d={PATHS[name]}
        fill={filled ? "currentColor" : "none"}
        stroke="currentColor"
        strokeWidth={filled ? 0.8 : 1.8}
        strokeLinecap="round"
        strokeLinejoin="round"
      />
    </svg>
  );
}
