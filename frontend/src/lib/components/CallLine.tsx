/** An encrypted call record displayed as an incoming or outgoing chat bubble. */
import CallIcon from "./CallIcons";
import { callLabel } from "#lib/calls/state";
import { t } from "#lib/i18n";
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
      data-media={call.media}
      data-component="CallLine"
    >
      <CallIcon name={call.media === "video" ? "video" : "phone"} size={19} />
      <span className="call-line-content">
        {/* "Voice call · Outgoing · 3 min" (the direction is in the line) or "Video call
            cancelled" with "Outgoing · 14:05" below (owner, 5 Dec 2026). */}
        <strong>{callLabel(call)}</strong>
        <span className="call-line-detail">
          {call.outcome === "completed" ? null : <>{call.outgoing ? t("calls.outgoing") : t("calls.incoming")} · </>}<time>{message.time}</time>
        </span>
      </span>
    </p>
  );
}
