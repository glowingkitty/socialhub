/**
 * A call in the chat history ("Voice call · 4:12", "Missed voice call"); tapping it calls back.
 * Mirrors `CallLineView` in the Apple app.
 */
import CallIcon from "./CallIcons";
import type { Message } from "#lib/types";
import "./CallScreen.css";

export default function CallLine({ message, onCall, disabled }: { message: Message; onCall(): void; disabled?: boolean }) {
  const call = message.call!;
  const missed = call.outcome !== "completed" && !call.outgoing;
  return (
    <button
      type="button"
      className={["call-line", missed ? "missed" : ""].filter(Boolean).join(" ")}
      onClick={onCall}
      disabled={disabled}
      aria-label={`${message.text}, ${message.time}. Call back`}
      data-component="CallLine"
    >
      <CallIcon name="phone" size={16} />
      <span>{message.text}</span>
      <time>{message.time}</time>
    </button>
  );
}
