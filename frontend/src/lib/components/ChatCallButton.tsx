/**
 * The one call button at the end of a one-to-one chat's header (owner, 5 Dec 2026, like
 * Telegram): a tap starts a voice call; pressing and holding (or a right-click, or Shift+Enter
 * from the keyboard) starts a video call straight away. The camera can still be switched on in a
 * voice call. While held, the button fills and shows the camera after `HOLD_MS`, so the press
 * says what it will do before the finger lifts. Apple: `ChatCallButton` in `CallViews.swift`
 * (with a haptic tick when the hold switches to video).
 *
 * Calls are only for people marked as met (owner, 6 Dec 2026; lib/calls/met.ts): with
 * `lockedReason` the button stays in place, dimmed, starts nothing, and explains why on tap (for
 * about 3 s) and while a mouse hovers, like the composer's locked attach button.
 */
import { useEffect, useRef, useState } from "react";
import CallIcon from "./CallIcons";
import Lucide from "./Lucide";
import { REFINED } from "#lib/refined";
import { t } from "#lib/i18n";
// The button's look lives with the chat header (scoped `.sc-chatspage`); loaded here too so the
// bare component preview matches the app.
import "../pages/ChatsPage.css";

/** How long a press must last to become a video call (Apple: `ChatCallHold.seconds`). */
export const HOLD_MS = 450;

interface Props {
  name: string;
  disabled?: boolean;
  /** Why calling isn't possible (not met yet); the button explains instead of calling. */
  lockedReason?: string;
  onCall: (media: "audio" | "video") => void;
}

export default function ChatCallButton({ name, disabled = false, lockedReason, onCall }: Props) {
  const [held, setHeld] = useState(false);
  const timer = useRef<number | null>(null);
  // A hold that already started the video call: the click that follows the release is ignored.
  const fired = useRef(false);
  const origin = useRef<{ x: number; y: number } | null>(null);
  const [hint, setHint] = useState(false);
  const hintTimer = useRef<number | null>(null);
  useEffect(() => () => { if (hintTimer.current !== null) clearTimeout(hintTimer.current); }, []);

  if (lockedReason) {
    const show = (seconds: number) => {
      setHint(true);
      if (hintTimer.current !== null) clearTimeout(hintTimer.current);
      hintTimer.current = seconds ? window.setTimeout(() => { setHint(false); hintTimer.current = null; }, seconds * 1000) : null;
    };
    const hide = () => {
      if (hintTimer.current !== null) clearTimeout(hintTimer.current);
      hintTimer.current = null;
      setHint(false);
    };
    return (
      <span className="sc-chatspage chat-call-wrap" data-component="ChatCallButton">
        <button
          type="button"
          className="sc-chatspage chat-call locked"
          aria-label={t("calls.a11yCallPerson", { name })}
          aria-disabled="true"
          aria-describedby="chat-call-hint"
          data-testid="chat-call"
          data-component="ChatCallButton"
          onPointerEnter={(event) => { if (event.pointerType === "mouse") show(0); }}
          onPointerLeave={(event) => { if (event.pointerType === "mouse") hide(); }}
          onContextMenu={(event) => event.preventDefault()}
          onClick={() => show(3)}
        >
          {REFINED ? <Lucide name="phone" size={20} /> : <CallIcon name="phone" size={22} />}
        </button>
        <span id="chat-call-hint" role="status" className={["sc-chatspage", "chat-call-hint", hint ? "shown" : "sr-only"].join(" ")} data-component="ChatCallButton">
          {lockedReason}
        </span>
      </span>
    );
  }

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
      aria-label={t("calls.a11yCallPerson", { name })}
      aria-description={t("calls.a11yCallButtonHint")}
      title={t("calls.callButtonTitle")}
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
      {REFINED ? <Lucide name={held ? "video" : "phone"} size={20} /> : <CallIcon name={held ? "video" : "phone"} size={22} />}
    </button>
  );
}
