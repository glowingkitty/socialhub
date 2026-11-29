/** Original line icons for calls (24×24, currentColor; docs/reports/media-inventory.md). */
export type CallIconName = "phone" | "hangup" | "mic" | "micOff" | "minimize" | "lock" | "relay";

const PATHS: Record<CallIconName, string> = {
  phone: "M6.6 3.5h2.6l1.4 4.1-2 1.5a11.5 11.5 0 0 0 6.3 6.3l1.5-2 4.1 1.4v2.6a2 2 0 0 1-2.2 2A16.4 16.4 0 0 1 4.6 5.7a2 2 0 0 1 2-2.2Z",
  hangup: "M3.3 14.6c4.9-4.4 12.5-4.4 17.4 0l-1.6 2.6-3.6-.9-.4-2.4a8.6 8.6 0 0 0-6.2 0l-.4 2.4-3.6.9Z",
  mic: "M12 3.5a3 3 0 0 1 3 3v5a3 3 0 0 1-6 0v-5a3 3 0 0 1 3-3ZM6 11.5a6 6 0 0 0 12 0M12 17.5v3M9 20.5h6",
  micOff: "M15 10V6.5a3 3 0 0 0-5.6-1.5M9 9.5v2a3 3 0 0 0 4.6 2.5M6 11.5a6 6 0 0 0 9.6 4.8M18 11.5a6 6 0 0 1-.5 2.4M12 17.5v3M9 20.5h6M4 4l16 16",
  minimize: "M6 9.5l6 6 6-6",
  lock: "M7.5 10.5V8a4.5 4.5 0 0 1 9 0v2.5M6 10.5h12v9.5H6zM12 14v2.5",
  relay: "M4 12h4l2-5 4 10 2-5h4",
};

export default function CallIcon({ name, size = 24 }: { name: CallIconName; size?: number }) {
  const filled = name === "phone" || name === "hangup";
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
