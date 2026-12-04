/** An encrypted call record displayed as an incoming or outgoing chat bubble. */
import CallIcon from "./CallIcons";
import { callLabel } from "#lib/calls/state";
import type { Message } from "#lib/types";
import "./CallScreen.css";

export default function CallLine({ message }: { message: Message }) {
  const call = message.call!;
  const missed = call.outcome === "missed" && !call.outgoing;
  return (
    <p
      className={["sc-chatspage", "call-line", missed ? "missed" : ""].filter(Boolean).join(" ")}
      data-system="call"
      data-outcome={call.outcome}
      data-direction={call.outgoing ? "outgoing" : "incoming"}
      data-component="CallLine"
    >
      <CallIcon name={call.media === "video" ? "video" : "phone"} size={19} />
      <span className="call-line-content">
        <strong>{callLabel(call)}</strong>
        <span className="call-line-detail">
          {call.outgoing ? "Outgoing" : "Incoming"} · <time>{message.time}</time>
        </span>
      </span>
    </p>
  );
}
