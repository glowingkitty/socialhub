/**
 * The one call button at the end of a one-to-one chat's header (owner, 5 Dec 2026, like
 * Telegram): a tap starts a voice call; pressing and holding (or a right-click, or Shift+Enter
 * from the keyboard) starts a video call straight away. The camera can still be switched on in a
 * voice call. While held, the button fills and shows the camera after `HOLD_MS`, so the press
 * says what it will do before the finger lifts. Apple: `ChatCallButton` in `CallViews.swift`
 * (with a haptic tick when the hold switches to video).
 */
import { useRef, useState } from "react";
import CallIcon from "./CallIcons";

/** How long a press must last to become a video call (Apple: `ChatCallHold.seconds`). */
export const HOLD_MS = 450;

interface Props {
  name: string;
  disabled?: boolean;
  onCall: (media: "audio" | "video") => void;
}

export default function ChatCallButton({ name, disabled = false, onCall }: Props) {
  const [held, setHeld] = useState(false);
  const timer = useRef<number | null>(null);
  // A hold that already started the video call: the click that follows the release is ignored.
  const fired = useRef(false);
  const origin = useRef<{ x: number; y: number } | null>(null);

  function cancel() {
    if (timer.current !== null) clearTimeout(timer.current);
    timer.current = null;
    origin.current = null;
    setHeld(false);
  }
  function video() {
    cancel();
    fired.current = true;
    // A short tick where the browser can (Android); Apple uses a haptic.
    try { navigator.vibrate?.(12); } catch { /* not supported */ }
    onCall("video");
  }

  return (
    <button
      type="button"
      className={["sc-chatspage", "chat-call", held ? "held" : ""].filter(Boolean).join(" ")}
      aria-label={`Call ${name}`}
      aria-description="Tap for a voice call. Press and hold, or right-click, for a video call."
      title="Voice call · hold for video"
      disabled={disabled}
      data-testid="chat-call"
      data-component="ChatCallButton"
      onPointerDown={(event) => {
        if (event.button !== 0) return;
        fired.current = false;
        origin.current = { x: event.clientX, y: event.clientY };
        setHeld(true);
        timer.current = window.setTimeout(video, HOLD_MS);
      }}
      onPointerMove={(event) => {
        // Moving away is not a hold (scrolling, dragging off the button).
        const start = origin.current;
        if (start && Math.hypot(event.clientX - start.x, event.clientY - start.y) > 12) cancel();
      }}
      onPointerUp={() => { if (timer.current !== null) cancel(); }}
      onPointerCancel={cancel}
      onPointerLeave={() => { if (timer.current !== null) cancel(); }}
      onContextMenu={(event) => {
        // Right-click (and the long-press menu on touch screens) is the video call.
        event.preventDefault();
        if (!fired.current && !disabled) video();
      }}
      onKeyDown={(event) => {
        if (event.key === "Enter" && event.shiftKey) {
          event.preventDefault();
          video();
        }
      }}
      onClick={(event) => {
        if (fired.current) {
          fired.current = false;
          event.preventDefault();
          return;
        }
        onCall("audio");
      }}
    >
      <CallIcon name={held ? "video" : "phone"} size={22} />
    </button>
  );
}
