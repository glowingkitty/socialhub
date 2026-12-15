import { messageTime } from "#lib/message-presentation";
/** An encrypted call record displayed as an incoming or outgoing chat bubble. */
import CallIcon from "./CallIcons";
import { callLabel } from "#lib/calls/state";
import { t } from "#lib/i18n";
import type { Message } from "#lib/types";
import "./CallScreen.css";

/** `by`: in group chats, who started a call you didn't start ("Lena · 14:05"). */
export default function CallLine({ message, by }: { message: Message; by?: string }) {
  const call = message.call!;
  const missed = call.outcome === "missed" && !call.outgoing;
  return (
    <p
      className={["sc-chatspage", "call-line", missed ? "missed" : ""].filter(Boolean).join(" ")}
      data-message-id={message.id}
      data-system="call"
      data-outcome={call.outcome}
      data-direction={call.outgoing ? "outgoing" : "incoming"}
      data-media={call.media}
      data-group={call.group ? "" : undefined}
      data-component="CallLine"
    >
      <CallIcon name={call.media === "video" ? "video" : "phone"} size={19} />
      <span className="call-line-content">
        {/* "Voice call · Outgoing · 3 min" (the direction is in the line) or "Video call
            cancelled" with "Outgoing · 14:05" below (owner, 5 Dec 2026). */}
        <strong>{callLabel(call)}</strong>
        <span className="call-line-detail">
          {call.group && !call.outgoing && by ? <>{by} · </>
            : call.outcome === "completed" ? null : <>{call.outgoing ? t("calls.outgoing") : t("calls.incoming")} · </>}<time dateTime={message.sentAt}>{messageTime(message)}</time>
        </span>
      </span>
    </p>
  );
}
