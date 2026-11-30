/**
 * A call in the chat history: a centred, muted system line like the group events ("Voice call ·
 * 4 min", "Missed voice call", "Declined voice call", "Call cancelled") with the time. Not a
 * button: new calls start from the call button in the chat's header. A missed incoming call is
 * shown in the accent colour. Mirrors `CallLineView` in the Apple app.
 */
import CallIcon from "./CallIcons";
import { callLabel } from "#lib/calls/state";
import type { Message } from "#lib/types";
import "./CallScreen.css";

export default function CallLine({ message }: { message: Message }) {
  const call = message.call!;
  const missed = call.outcome === "missed" && !call.outgoing;
  return (
    <p
      className={["sc-chatspage", "system-line", "call-line", missed ? "missed" : ""].filter(Boolean).join(" ")}
      data-system="call"
      data-outcome={call.outcome}
      data-component="CallLine"
    >
      <CallIcon name="phone" size={13} />
      <span>{callLabel(call)}</span>
      <time className="sc-chatspage">{message.time}</time>
    </p>
  );
}
